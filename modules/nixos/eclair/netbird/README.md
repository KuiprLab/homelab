```mermaid
flowchart TB
  internet(("Internet"))

  subgraph eclair["eclair · 46.38.236.192"]
    subgraph bridge["podman network · 10.88.0.0/16"]
      traefik["netbird-traefik<br/>10.88.0.2 · 80/443"]
      dashboard["netbird-dashboard<br/>:80"]
      server["netbird-server<br/>:80 · 3478/udp"]
      proxy["netbird-proxy<br/>:8443 · 51820/udp"]
      crowdsec["netbird-crowdsec<br/>LAPI :8080 · appsec :7422"]
    end

    env["netbird-proxy-env<br/>systemd oneshot"]
    keys[["sops secrets<br/>lapi key · proxy key"]]
    acme[("acme.json")]
    data[("/var/lib/netbird<br/>config · sqlite")]
    certs[("/var/lib/netbird-proxy<br/>certs")]
    csdata[("/var/lib/netbird-crowdsec<br/>etc · data")]
  end

  internet -->|"https · tls-alpn-01"| traefik
  internet -->|"stun 3478"| server
  internet -->|"wireguard 51820"| proxy

  traefik -->|"host netbird.ext"| dashboard
  traefik -->|"api · oauth2 · grpc · relay"| server
  traefik -->|"tcp passthrough · proxy protocol v2"| proxy
  traefik -->|"bouncer stream · appsec"| crowdsec
  traefik --- acme

  proxy -->|"management · token"| server
  proxy -->|"ip reputation"| crowdsec
  proxy --- certs
  server --- data
  crowdsec --- csdata

  keys -->|"key file"| traefik
  keys --> crowdsec
  env -.->|"reads"| keys
  env -->|"writes env file"| proxy
```
