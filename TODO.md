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

## gluetun

Runs as a sidecar in the slskd and tidarr pods, which share the pod network namespace with it. The app port and 9999
are in `FIREWALL_INPUT_PORTS`; `10.42.0.0/16` and `10.43.0.0/16` are in `FIREWALL_OUTBOUND_SUBNETS` so cluster DNS and
Traefik keep working. slskd also keeps Mullvad's forwarded port 47594 through `FIREWALL_VPN_INPUT_PORTS`, or inbound
Soulseek peers would be dropped.

Open: both pods still read a placeholder Secret, so the tunnel never handshakes and egress goes nowhere. Create the
item `gluetun` in the `Homelab` vault with the fields `WIREGUARD_PRIVATE_KEY` and `WIREGUARD_ADDRESSES`, point
`cluster/apps/music/namespace.nix` at it, and drop the placeholder.

## Stays a NixOS unit

- **technitium** (`services/technitium.nix`) — authoritative DNS for the LAN. It cannot live in the cluster: pods need
  DNS to start, and Technitium answers that DNS. Port it to `modules/nixos/common/` as a host unit.
- **restic** (`services/backup/restic.nix`) — backs up to `b2:kuipr-restic` with a prune timer and a verify timer.
- **btrfs-snapshots** (`services/backup/btrfs-snapshots.nix`) — read-only snapshots per filesystem.

Both backup units cover host paths. Once the cluster holds state, they must also cover the PVCs in the next section.

## Impermanence

All services now run in k8s, the underlying OS should be agnostic, and not hold any information.
To that end enable impermanence such that there cannot exist any non-nix generated files on the underlying host.
Some exceptions need to be made for a) the units described above that stay as nixos units and b) the path bindings/concrete 
folders k3s writes to when storing data of pods.

## Gaps before cutover

- [ ] Back up the volumes that now hold state: `pocket-id-data`, `gotify-data`, `beszel-hub-data`, `traefik-acme`,
      `homeassistant-config`, the unifi StatefulSet claims, and the music and paperless hostPaths. A `local-path` PVC
      lives under `/var/lib/rancher/k3s/storage`, so the restic unit can take it as a path.
- [ ] Secrets for the remaining apps: `paperless` (`PAPERLESS_SECRET_KEY`, `PAPERLESS_SOCIALACCOUNT_PROVIDERS`),
      `paperless-rclone` (`rclone.conf`), and the Mullvad keys for `gluetun`.
- [ ] The paperless OIDC client: the provider id inside the `PAPERLESS_SOCIALACCOUNT_PROVIDERS` JSON decides the
      callback URL, so confirm `PocketIDOIDCClients.paperless` matches it.
- [ ] Home Assistant shuts tiramisu down over SSH. `tiramisu` must resolve from the pod, or the switch needs its LAN IP.
- [ ] Traefik runs with `--serversTransport.insecureSkipVerify=true`, because the UniFi console serves a self-signed
      certificate and Traefik ignores a cross-provider `serverstransport` annotation. Revisit if a second HTTPS backend
      with a real certificate appears.
- [ ] UpSnap is gone; the WoL switches live in `homeassistant.nix`. Only tiramisu is configured.
- [ ] The paperless backup CronJob drops the healthchecks.io ping the old unit sent. Radar sees a failed Job, but a
      missed run that never starts is silent.

## Prod cutover

- [ ] Move Technitium off the old host before the switch. Nothing else on the LAN resolves without it.
- [ ] Point comin on sorbet at this repository, then push a signed commit to `main`.
- [ ] Move the ext/int DNS records as each service lands.
- [ ] Delete `services/` in the old repository once sorbet boots from this one.

## Dropped on purpose

- **lldap** — replaced by Pocket ID.
- **podman-proxy-network** — the k3s pod network replaces it.
- **exit-node** — Pangolin newt covers the tunnel role.
- **navidrome** — Aurral provides the Subsonic API.
- **upsnap** — Home Assistant sends the magic packets itself; one `wake_on_lan` switch per machine.
