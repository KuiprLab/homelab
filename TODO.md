# Migration TODO

What still runs in the old repository and where it belongs here.

The split rule: a thing that becomes a Kubernetes object goes to `cluster/apps/<namespace>/`. A thing the node must
have before kubelet can start, or that owns a host resource, stays a NixOS unit under `modules/nixos/`.

- [x] k3s node, Flux, rendered manifests
- [x] Traefik with ACME, Pocket ID, 1Password operator, Radar, whoami
- [x] Gotify, iGotify, Beszel, Home Assistant
- [x] Music: aurral, tidarr, koito, slskd, multi-scrobbler, samba, subtidal (navidrome dropped)
- [x] Paperless with tika, gotenberg, redis and ollama, plus a nightly export CronJob

Every workload now runs in the cluster. What remains is the node work and the cutover.

## Backup Strategy

The per-app move list, with the source path and the target claim for every service, is in [migrate.md](migrate.md).

Previously I had **restic** (`services/backup/restic.nix`) which backs up to `b2:kuipr-restic` with a prune timer and a verify timer.
Because I am now using Kubernetes the strategy needs to be reworked to be k8s native. This means researching backup
tools/functionality that can backup PVCs and/or volumes while still keeping withing the 10Gb limit of free Backblaze.

https://docs.k8up.io/k8up/2.16/index.html seems like the closest fit. It uses restic under the hood so not much of the ergonomics
changes. It also runs directly inside k8s as an operator. 

### 3-2-1 Backup

- 3: one live copy, one on backblaze and one on my HDD in sorbet
- 2: two media types: HDD and cloud
- 1: one offsite in backblaze

## Stays a NixOS unit

- **technitium** (`services/technitium.nix`) — authoritative DNS for the LAN. It cannot live in the cluster: pods need
  DNS to start, and Technitium answers that DNS. Port it to `modules/nixos/common/` as a host unit.
- **btrfs-snapshots** (`services/backup/btrfs-snapshots.nix`) — read-only snapshots per filesystem.

These units will still live on sorbet i.e. they need to be ported to the new setup. In the end sorbet will contai nthe
following: technitium, btrfs-snapshots, and k3s.

## Impermanence

All workloads run in the cluster, so the OS holds no state of its own. Every mutable path is bind-mounted from
`/persist`, and `checks.persistence` fails the build when a `hostPath` is not covered.

Verified on `sorbet-dev`: after a reboot the bind mounts return, no unit fails, and k3s, Flux and every pod come back
with their data.

- [x] `environment.persistence."/persist"` on both sorbet configs.
- [x] `checks.persistence` compares the rendered `hostPath`s with the list.
- [ ] Copy the production data into `/persist` before the node switches over. A move is enough when `/` and `/persist`
      are the same filesystem, a copy when they are not.
- [ ] Then mount `/` on tmpfs and `/persist` on the ext4 partition, with `/nix` bind-mounted from `/persist/nix`. That
      is the step that actually discards everything else at boot.

Do not make the root tmpfs until the new cluster has every app restored and verified. The old root is the rollback path.

### Copying prod data

Two quirks cost a round trip on dev, so expect them:

1. `files` entries (`/etc/machine-id`, the SSH host keys) need `enableDebugging = true`. The mount script takes four
   arguments and systemd drops a trailing empty one.
2. The same script refuses to mount over a file that already exists and is non-empty. Delete the originals after copying
   them, or the units fail.

```sh
sudo systemctl stop 'podman-*' comin
sudo mkdir -p /persist

# Directories: move when same filesystem, rsync when not.
for d in etc/rancher var/lib/cni var/lib/kubelet var/lib/rancher var/lib/comin var/lib/rex \
         var/lib/technitium-converge var/lib/technitium-dns-server var/lib/koito \
         var/lib/multi-scrobbler var/lib/paperless var/lib/slskd var/lib/subtidal \
         var/lib/private var/lib/nixos var/log/journal; do
  sudo mkdir -p "/persist/$(dirname "$d")"
  sudo rsync -aHAX --info=progress2 "/$d/" "/persist/$d/"
done

sudo install -D -m 0400 /var/lib/sops/age-key.txt /persist/var/lib/sops/age-key.txt
sudo install -D -m 0444 /etc/machine-id /persist/etc/machine-id
sudo mkdir -p /persist/etc/ssh
sudo cp -a /etc/ssh/ssh_host_* /persist/etc/ssh/
sudo mkdir -p /persist/home/daniel
sudo rsync -aHAX /home/daniel/music-inbox /home/daniel/slskd-downloads /persist/home/daniel/

# The mount script will not link over these.
sudo rm -f /etc/machine-id /etc/ssh/ssh_host_*

sudo nixos-rebuild switch --flake .#sorbet
sudo reboot
```

Verify with `findmnt -T /var/lib/rancher`, `systemctl --failed`, and `kubectl get pods -A`.

What must survive, and why:

| path | why |
| --- | --- |
| `/var/lib/sops/age-key.txt` | decrypts every host secret; losing it loses the host |
| `/etc/machine-id` | DHCP client id, journald and the k3s node identity |
| `/etc/ssh/ssh_host_*` | host keys; regenerating them breaks every known_hosts |
| `/var/lib/rancher` | cluster state, SQLite datastore, pod logs and every `local-path` volume |
| `/var/lib/kubelet`, `/var/lib/cni`, `/etc/rancher` | kubelet, CNI state and the kubeconfig |
| `/var/lib/comin`, `/var/lib/rex` | deployment agent and the tsnet state |
| `/var/lib/technitium-dns-server`, `/var/lib/technitium-converge` | DNS and DHCP state, blocklists, the applied SSO hash |
| `/var/lib/{koito,multi-scrobbler,paperless,slskd,subtidal}` | hostPath state of the pods |
| `/var/lib/nixos` | the UID and GID map; without it users return with other ids and lose their own files |
| `/var/lib/private`, `/var/log/journal` | private service state and the journal |
| `/home/daniel/music-inbox`, `/home/daniel/slskd-downloads` | hostPath directories aurral consumes and slskd fills |
| `/media/data` | own btrfs disk, not part of the root filesystem |

## Gaps before cutover

- [x] Back up the volumes that now hold state: `pocket-id-data`, `gotify-data`, `beszel-hub-data`, `traefik-acme`,
      `homeassistant-config`, the unifi StatefulSet claims, and the music and paperless hostPaths. A `local-path` PVC
      lives under `/var/lib/rancher/k3s/storage`, so the restic unit can take it as a path.
- [x] Traefik no longer disables certificate verification globally. UniFi's router lives in the file provider, where a
      service can name a `ServersTransport`; an Ingress annotation is ignored across providers. Verified: the console
      answers 200 and no `x509` error appears.
- [x] The paperless backup Job pings healthchecks.io before the sync, after success and on failure. A run that never
      starts is the absence of a ping, which the check reports.
- [x] The item `paperless-backup-ping` holds the `url`. A job run completes and pings it; a run that never starts is
      the missing ping. An assertion now refuses item titles in `itemPath`, because two items shared one and the lookup
      became ambiguous.

## Data Preservation Strategy

Find a strategy that lets me cut over to k8s without losing data: Once the PR
https://github.com/KuiprLab/homelab/pull/766 is merged, comin will spring into action and replace the whole setup with 
kubernetes. The main challenge is that the cluster runs on the **same** machine that also runs the current podman setup. 

1. Backup **all** data to the HDD
2. **Verify** if the backups are restorable/complete
3. Cut over to kubernetes and wait for the cluster to be green
4. **Restore** the backups from step one, verify that all the data is present
5. Back up immediatly to B2, verify that the backups are restorable/complete


WARNING: The Unifi dashboard my need to be a special case as I need to transfer it in such a way that the stuff gets
migrated instead of me having to reset it manually

## Prod cutover

- [ ] Point comin on sorbet at this repository, then push a signed commit to `main`.
- [ ] Move the ext/int DNS records as each service lands.
- [ ] Delete `services/` in the old repository once sorbet boots from this one.

## Dropped on purpose

- **lldap** — replaced by Pocket ID.
- **podman-proxy-network** — the k3s pod network replaces it.
- **exit-node** — Pangolin newt covers the tunnel role.
- **navidrome** — Aurral provides the Subsonic API.
- **upsnap** — Home Assistant sends the magic packets itself; one `wake_on_lan` switch per machine.

## TODOs After Cutover

### gluetun

Open: both pods still read a placeholder Secret, so the tunnel never handshakes and egress goes nowhere. Create the
item `gluetun` in the `Homelab` vault with the fields `WIREGUARD_PRIVATE_KEY` and `WIREGUARD_ADDRESSES`, point
`cluster/apps/music/namespace.nix` at it, and drop the placeholder.

### Home Assistant

HAS needs to be tweaked a bit -> run MCP against Deepseek to fix.
UpSnap is gone; the WoL switches live in `homeassistant.nix`. Only tiramisu is configured.

## Gaps after cutover

- [ ] Second backup target: k8up cannot write to a `hostPath`, so the HDD on sorbet needs either a local S3 on
      `/media/data` or a nightly `restic copy` from B2. Revisit once the cluster is live. The PVC backups to B2 work
      without it.

- [ ] Secrets for the remaining apps: `paperless` (`PAPERLESS_SECRET_KEY`, `PAPERLESS_SOCIALACCOUNT_PROVIDERS`),
      `paperless-rclone` (`rclone.conf`), and the Mullvad keys for `gluetun`.
- [ ] The paperless OIDC client: the provider id inside the `PAPERLESS_SOCIALACCOUNT_PROVIDERS` JSON decides the
      callback URL, so confirm `PocketIDOIDCClients.paperless` matches it.
- [ ] Home Assistant shuts tiramisu down over SSH. `tiramisu` must resolve from the pod, or the switch needs its LAN IP.
