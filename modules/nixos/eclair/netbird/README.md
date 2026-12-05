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
  end

  internet -->|"tcp 80 · 443"| traefik
  internet -->|"udp 3478"| server
  internet -->|"udp 51820"| proxy

  traefik -->|"host netbird.ext"| dashboard
  traefik -->|"api · oauth2 · grpc · relay"| server
  traefik -->|"tcp passthrough · proxy protocol v2"| proxy
  traefik -->|"bouncer stream · appsec"| crowdsec

  proxy -->|"management · grpc"| server
  proxy -->|"ip reputation"| crowdsec
```
