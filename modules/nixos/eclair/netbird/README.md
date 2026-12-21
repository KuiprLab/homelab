```mermaid
flowchart TB
  internet(("Internet"))

  subgraph eclair["eclair · 46.38.236.192"]
    subgraph bridge["podman network · 10.88.0.0/16"]
      traefik["netbird-traefik<br/>10.88.0.2 · 80/443"]
      dashboard["netbird-dashboard<br/>:80"]
      server["netbird-server<br/>:80 · 3478/udp"]
      proxy["netbird-proxy<br/>:8443 · 51820/udp"]
      crowdsec["netbird-crowdsec<br/>:8080 · :7422"]
      webui["netbird-crowdsec-web-ui<br/>loopback :3000"]
    end
  end

  internet -->|"tcp 80 · 443"| traefik
  internet -->|"udp 3478"| server
  internet -->|"udp 51820"| proxy

  traefik -->|"host netbird.ext"| dashboard
  traefik -->|"api · oauth2 · grpc · relay"| server
  traefik -->|"tcp passthrough · proxy protocol v2"| proxy
  traefik -.->|"*.ext certificate from acme.json"| proxy
  traefik -->|"bouncer · appsec"| crowdsec

  proxy -->|"management · grpc"| server
  proxy -->|"decisions"| crowdsec
  webui -->|"lapi"| crowdsec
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
zone. The public services come from `modules/_extServices.nix`, and one entry adds the cluster Ingress, Anubis
proxy, network resource, reverse proxy service and gatus endpoint.

A container on eclair's podman bridge cannot be a proxy target. The proxy dials every target through its embedded
NetBird client, so only peers and routed resources answer. Traefik serves gatus on `uptime.ext.kuipr.de` instead.

The internal names sit in the `internal` group, and the `vpn-users` group holds the peers that may reach them. The
public services sit in `external`, which no policy names, so a peer cannot reach them through the tunnel. The account
still carries its default `All` to `All` accept rule: disable it once the phone reaches the int names.

## CrowdSec

`netbird-crowdsec` runs the LAPI and the AppSec listener in one container. Two bouncer keys are generated at first
start and stay on the host under `/var/lib/netbird-crowdsec/keys`:

- `proxy` feeds `netbird-proxy-env`, which writes `NB_PROXY_CROWDSEC_API_URL` and `NB_PROXY_CROWDSEC_API_KEY`.
- `dashboard` is mounted read-only into Traefik and named by `crowdsecLapiKeyFile`, so no secret enters the store.

Traefik loads `crowdsec-bouncer-traefik-plugin` at start and applies the `netbird-crowdsec` middleware to the dashboard
router and to `netbird-dashboard-api`. That router owns `/api` and `/oauth2` at priority 110. `netbird-backend` keeps
only `/relay` and `/ws-proxy/`, so a missing middleware cannot send those paths to the uninspected backend.

AppSec blocks a matched request. It passes a request when the LAPI or the AppSec listener
cannot answer, so a CrowdSec restart does not close the management API. The plugin keeps
the last decision cache through an outage.

Per-service enforcement stays off until each reverse proxy service is set to `Enforce` in the dashboard. The default
`Observe` and `Off` values never block.

The web UI answers on `crowdsec.int.kuipr.de`. Eclair terminates TLS and the cluster forwards the name to eclair,
because the LAPI is local to eclair. `just crowdsec` still forwards `127.0.0.1:3000` for a direct look. Its first start
asks for the administrator account.

CrowdSec mode is set per reverse proxy service, not by tofu: the provider has no `crowdsec_mode` field. All four
services run `Enforce`. A new service needs the dropdown set once.

Both bouncers register by name, so a new key needs a reset of `/var/lib/netbird-crowdsec/data` too. Delete the keys
directory only together with that volume.

Check both routers after a change:

```bash
curl -ks -o /dev/null -w '%{http_code}\n' https://netbird.ext.kuipr.de/.env
curl -ks -o /dev/null -w '%{http_code}\n' https://netbird.ext.kuipr.de/api/.env
```

Both answer `403`. A `404` means a router rule is gone, not that AppSec works.

## gatus checks

gatus runs on eclair, but neither it nor the proxy can reach the LAN: the int names answer on `192.168.0.85`, which
this host does not route. `tofu/monitor.tf` mints a reusable setup key for a second peer, `eclair-monitor`, and writes
it to `/var/lib/netbird-monitor/env`. The key puts the peer in `vpn-users`, so the `vpn-internal` policy admits it.

That peer runs the netbird client in userspace mode and serves its SOCKS5 listener on the podman bridge, so the host
routing table stays untouched. gatus sends the int checks through `socks5://netbird-monitor:1080`. The listener carries
no authentication, so any container on that bridge can use the tunnel.

The cluster operator owns the network and the `int-edge` resource. Its resource names come from the CR UID, so that
one entry keeps a UUID name.
