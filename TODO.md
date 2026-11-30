# Migration TODO

What still runs in the old repository and where it belongs here.

The split rule: a thing that becomes a Kubernetes object goes to `cluster/apps/<namespace>/`. A thing the node must
have before kubelet can start, or that owns a host resource, stays a NixOS unit under `modules/nixos/`.

- [x] k3s node, Flux, rendered manifests
- [x] Traefik with ACME, Pocket ID, 1Password operator, Radar, whoami
- [x] Gotify, iGotify, Beszel, Home Assistant
- [x] Music: aurral, tidarr, koito, slskd, multi-scrobbler, samba, subtidal (navidrome missing)

## Workloads for the cluster

| service | old repo | port | notes |
|---|---|---|---|
| paperless | `services/paperless/paperless.nix` | 8000 | Needs three objects: `paperless`, `ollama` (1118), `paperless-backup`. Consume directory on the node. |

### gluetun

Done: `cluster/apps/music/_gluetun.nix` runs as a sidecar in the slskd and tidarr pods, which share the pod network
namespace with it. The app port and 9999 are in `FIREWALL_INPUT_PORTS`; `10.42.0.0/16` and `10.43.0.0/16` are in
`FIREWALL_OUTBOUND_SUBNETS` so cluster DNS and Traefik keep working. slskd also keeps Mullvad's forwarded port 47594
through `FIREWALL_VPN_INPUT_PORTS`, or inbound Soulseek peers would be dropped.

Open: `cluster/apps/music/namespace.nix` holds a placeholder Secret with fake keys, so gluetun exits on
`private key is not valid` and both pods crash-loop. Replace it with a `OnePasswordItem` named `gluetun` once the
item holds the two fields `WIREGUARD_PRIVATE_KEY` and `WIREGUARD_ADDRESSES`. The operator accepts a title as
`itemNameOrID`, so no UUID is needed.

## Stays a NixOS unit

- **technitium** (`services/technitium.nix`) — authoritative DNS for the LAN. It cannot live in the cluster: pods need
  DNS to start, and Technitium answers that DNS. Port it to `modules/nixos/common/` as a host unit, or decide that a
  second host runs it.
- **restic** (`services/backup/restic.nix`) — backs up to `b2:kuipr-restic` with a prune timer and a verify timer.
- **btrfs-snapshots** (`services/backup/btrfs-snapshots.nix`) — read-only snapshots per filesystem.

Both backup units currently cover host paths. Once the cluster holds state, they must also cover the PVCs listed in the
next section.

## Cluster gaps before cutover

- [ ] Back up the volumes that now hold state: `pocket-id-data`, `gotify-data`, `beszel-hub-data`, `traefik-acme`,
      `homeassistant-config`, and the music hostPaths. A `local-path` PVC lives under
      `/var/lib/rancher/k3s/storage`, so the restic unit can take it as a path.
- [ ] Forward auth for tidarr. Its OIDC env crash-loops on `pnpm CLI is missing at /shared/.local/share/pnpm`; the
      plugin gate avoids that entirely.
- [ ] Secrets for the remaining music apps: `samba` password rotation and the Koito API key that multi-scrobbler
      needs. Dev has an empty Koito database, so its key must be created there.
- [ ] Decide whether aurral and tidarr keep their own OIDC or move behind the forward-auth gate with the rest.

## Prod cutover

- [ ] Move Technitium off the old host before the switch. Nothing else on the LAN resolves without it.
- [ ] Point comin on sorbet at this repository, then push a signed commit to `main`.
- [ ] Move the ext/int DNS records as each service lands.
- [ ] Delete `services/` in the old repository once sorbet boots from this one.

## Dropped on purpose

- **lldap** — replaced by Pocket ID.
- **podman-proxy-network** — the k3s pod network replaces it.
- **exit-node** — Pangolin newt covers the tunnel role.
- **navidrome** -- Aurral provides Subsonic API
- **upsnap** -- Home Assistant sends the magic packets itself; one `wake_on_lan` switch per machine.
