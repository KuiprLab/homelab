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

OpenTofu owns the NetBird account. `_tofu.nix` copies `tofu/` into `/var/lib/opentofu/netbird`, runs `init` and
`apply` on activation and hourly, and keeps the state in that directory.

The provider calls `https://netbird.ext.kuipr.de`. eclair has no hairpin NAT, so `/etc/hosts` points that name at
Traefik on the podman bridge.

The management token is a PAT in `secrets/eclair/netbird.env` as `NB_PAT`. Create one in the dashboard and rotate it
with `opsops edit secrets/eclair/netbird.env`.

`just tofu` runs `plan` as root over ssh. Pass `apply` to change the account.

An existing zone needs one `tofu import netbird_dns_zone.cluster <zone-id>`.

The first apply creates only the zone. The network `sorbet` and the `int-edge` resource come from the operator, so
the data sources fail until it reconciles, and the hourly run picks them up afterwards. Each service targets traefik
on port 80 and passes the Host header, so no service ClusterIP enters the configuration.
