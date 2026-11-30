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

All workloads run in the cluster, so the OS should hold no state of its own. Enable impermanence so no file that Nix did
not generate survives a reboot, with a short allow-list.

- [x] `environment.persistence."/persist"` is configured on sorbet; every mutable path below is bind-mounted from there.
- [ ] Move the existing data into `/persist` **before** the first activation, or the bind mounts hide it. With console
      access, on a quiet node:

      ```sh
      sudo systemctl stop k3s
      sudo mkdir -p /persist
      for d in etc/rancher var/lib/cni var/lib/comin var/lib/kubelet var/lib/koito \
               var/lib/multi-scrobbler var/lib/private var/lib/rancher var/lib/slskd \
               var/lib/subtidal var/lib/technitium-converge var/lib/technitium-dns-server; do
        sudo mkdir -p "/persist/$(dirname "$d")"
        sudo mv "/$d" "/persist/$d"
      done
      sudo install -D -m 0400 /var/lib/sops/age-key.txt /persist/var/lib/sops/age-key.txt
      sudo mv /home/daniel/slskd-downloads /persist/home/daniel/ 2>/dev/null || true
      sudo nixos-rebuild switch --flake .#sorbet
      sudo reboot
      ```

- [ ] Then mount `/` on tmpfs and `/persist` on the ext4 partition, with `/nix` bind-mounted back from `/persist/nix`.
      That is the step that actually makes the root ephemeral; it needs the data above to be in place already.

What must survive, and why:

| path | why |
| --- | --- |
| `/var/lib/sops/age-key.txt` | decrypts every host secret; losing it loses the host |
| `/var/lib/rancher/k3s` | cluster state, SQLite datastore and pod logs |
| `/var/lib/rancher/k3s/storage` | every `local-path` PersistentVolume, so all PVC data |
| `/var/lib/kubelet`, `/var/lib/cni`, `/etc/rancher` | kubelet, CNI state and the kubeconfig |
| `/var/lib/comin` | the deployment agent's checkout and state |
| `/var/lib/technitium-dns-server` | DNS and DHCP configuration, blocklists, leases |
| `/var/lib/technitium-converge` | the applied SSO hash, so the converge does not reapply it |
| `/media/data` | music, paperless media, ollama models, btrfs snapshots |
| `/var/lib/slskd`, `/var/lib/koito`, `/var/lib/subtidal`, `/var/lib/multi-scrobbler` | hostPath state of the music pods |
| `/home/daniel/slskd-downloads` | downloads that slskd writes |
| `/var/lib/private` | passwords and other service state that NixOS puts there |

Everything else on `/` is rebuilt from the flake. The hostPath directories under `/var/lib` are the fragile ones: their
data is not a PVC, so k8up does not back it up.

## Gaps before cutover

- [x] Back up the volumes that now hold state: `pocket-id-data`, `gotify-data`, `beszel-hub-data`, `traefik-acme`,
      `homeassistant-config`, the unifi StatefulSet claims, and the music and paperless hostPaths. A `local-path` PVC
      lives under `/var/lib/rancher/k3s/storage`, so the restic unit can take it as a path.
- [ ] Traefik runs with `--serversTransport.insecureSkipVerify=true`, because the UniFi console serves a self-signed
      certificate and Traefik ignores a cross-provider `serverstransport` annotation. Revisit if a second HTTPS backend
      with a real certificate appears.
- [ ] The paperless backup CronJob drops the healthchecks.io ping the old unit sent. Radar sees a failed Job, but a
      missed run that never starts is silent.

## Data Preservation Strategy

Find a strategy that lets me cut over to k8s without losing data: Once the PR
https://github.com/KuiprLab/homelab/pull/766 is merged, comin will spring into action and replace the whole setup with 
kubernetes. The main challenge is that the cluster runs on the **same** machine that also runs the current podman setup. 

1. Backup **all** data to the HDD
2. **Verify** if the backups are restorable/complete
3. Cut over to kubernetes and wait for the cluster to be green
4. **Restore** the backups from step one, verify that all the data is present
5. Back up immediatly to B2, verify that the backups are restorable/complete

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
