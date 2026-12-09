```mermaid
flowchart TB
  internet(("Internet"))

  subgraph eclair["eclair · 46.38.236.192"]
    subgraph bridge["podman network · 10.88.0.0/16"]
      traefik["netbird-traefik<br/>10.88.0.2 · 80/443"]
      dashboard["netbird-dashboard<br/>:80"]
      server["netbird-server<br/>:80 · 3478/udp"]
      proxy["netbird-proxy<br/>:8443 · 51820/udp"]
    end
  end

  internet -->|"tcp 80 · 443"| traefik
  internet -->|"udp 3478"| server
  internet -->|"udp 51820"| proxy

  traefik -->|"host netbird.ext"| dashboard
  traefik -->|"api · oauth2 · grpc · relay"| server
  traefik -->|"tcp passthrough · proxy protocol v2"| proxy
  traefik -.->|"*.ext certificate from acme.json"| proxy

  proxy -->|"management · grpc"| server
```

## Account configuration

OpenTofu owns the reverse proxy services. `_tofu.nix` copies `tofu/` into `/var/lib/opentofu/netbird`, runs `init` and
`apply` on activation and hourly, and keeps the state in that directory.

The provider calls `https://netbird.ext.kuipr.de`. eclair has no hairpin NAT, so `/etc/hosts` points that name at
Traefik on the podman bridge.

The management token is a PAT in `secrets/eclair/netbird.env` as `NB_PAT`. Create one in the dashboard and rotate it
with `opsops edit secrets/eclair/netbird.env`.

`just tofu` runs `plan` as root over ssh. Pass `apply` to change the account.

Two lists feed the render. The int names come from `lanNames` in `modules/flake/_constants.nix`, filtered by the int
zone. The public services come from the `proxyServices` map in `_tofu.nix`, and one entry adds both a network resource
and a reverse proxy service.

A container on eclair's podman bridge cannot be a proxy target. The proxy dials every target through its embedded
NetBird client, so only peers and routed resources answer. Traefik serves gatus on `uptime.ext.kuipr.de` instead.

The internal names sit in the `internal` group, and the `vpn-users` group holds the peers that may reach them. The
public services sit in `external`, which no policy names, so a peer cannot reach them through the tunnel. The account
still carries its default `All` to `All` accept rule: disable it once the phone reaches the int names.

## gatus checks

gatus runs on eclair, but neither it nor the proxy can reach the LAN: the int names answer on `192.168.0.85`, which
this host does not route. `tofu/monitor.tf` mints a reusable setup key for a second peer, `eclair-monitor`, and writes
it to `/var/lib/netbird-monitor/env`. The key puts the peer in `vpn-users`, so the `vpn-internal` policy admits it.

That peer runs the netbird client in userspace mode and serves its SOCKS5 listener on the podman bridge, so the host
routing table stays untouched. gatus sends the int checks through `socks5://netbird-monitor:1080`. The listener carries
no authentication, so any container on that bridge can use the tunnel.

The cluster operator owns the network and the `int-edge` resource. Its resource names come from the CR UID, so that
one entry keeps a UUID name.
