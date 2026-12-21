{
  config,
  pkgs,
  ...
}: let
  constants = import ../../../flake/_constants.nix;

  domain = "netbird.${constants.extDomain}";
  # The web UI answers on the int edge; the cluster forwards to this host.
  uiHost = "crowdsec.${constants.intDomain}";
  stateDir = "/var/lib/netbird-traefik";
  email = "62436912+frostplexx@users.noreply.github.com";

  # The file provider replaces the compose labels: the routes become visible in
  # the store instead of in the container runtime.
  staticConfig = (pkgs.formats.yaml {}).generate "traefik.yaml" {
    global = {
      checkNewVersion = false;
      sendAnonymousUsage = false;
    };

    log.level = "INFO";
    accessLog = {};

    entryPoints = {
      web = {
        address = ":80";
        http = {
          aliasHeadersStrategy = "delete";
          redirections.entryPoint = {
            to = "websecure";
            scheme = "https";
          };
        };
      };
      websecure = {
        address = ":443";
        http = {
          aliasHeadersStrategy = "delete";
          # One wildcard covers the dashboard and every proxy service name.
          tls = {
            certResolver = "letsencrypt";
            domains = [{main = "*.${constants.extDomain}";}];
          };
        };
        # gRPC signal streams and the proxy websocket outlive the 60s default.
        transport.respondingTimeouts = {
          readTimeout = 0;
          writeTimeout = 0;
          idleTimeout = 0;
        };
      };
    };

    providers.file.filename = "/etc/traefik/dynamic.yaml";

    experimental.plugins.bouncer = {
      moduleName = "github.com/maxlerebourg/crowdsec-bouncer-traefik-plugin";
      version = "v1.7.1";
    };

    serversTransport.forwardingTimeouts = {
      responseHeaderTimeout = "0s";
      idleConnTimeout = "0s";
    };

    certificatesResolvers.letsencrypt.acme = {
      inherit email;
      storage = "/letsencrypt/acme.json";
      # DNS-01 needs no inbound port and is the only way to a wildcard.
      dnsChallenge = {
        provider = "bunny";
        resolvers = ["1.1.1.1:53" "9.9.9.9:53"];
      };
    };
  };

  dynamicConfig = (pkgs.formats.yaml {}).generate "traefik-dynamic.yaml" {
    http = {
      # The plugin reads the bouncer key from the host, so no secret enters the store.
      middlewares.netbird-crowdsec.plugin.bouncer = {
        enabled = true;
        crowdsecMode = "stream";
        # A CrowdSec restart must not close the management API: keep the last cache
        # and pass a request when AppSec cannot answer.
        updateMaxFailure = -1;
        crowdsecLapiScheme = "http";
        crowdsecLapiHost = "netbird-crowdsec:8080";
        crowdsecLapiKeyFile = "/crowdsec/dashboard";
        crowdsecAppsecEnabled = true;
        crowdsecAppsecHost = "netbird-crowdsec:7422";
        crowdsecAppsecFailureBlock = false;
        crowdsecAppsecUnreachableBlock = false;
      };

      middlewares.netbird-anubis.forwardAuth = {
        address = "http://anubis-netbird:8080/.within.website/x/cmd/anubis/api/check";
        trustForwardHeader = true;
      };

      routers = {
        netbird-anubis = {
          rule = "Host(`${domain}`) && PathPrefix(`/.within.website`)";
          entryPoints = ["websecure"];
          service = "netbird-anubis";
          priority = 1000;
        };
        netbird-dashboard = {
          rule = "Host(`${domain}`)";
          entryPoints = ["websecure"];
          service = "netbird-dashboard";
          middlewares = ["netbird-crowdsec" "netbird-anubis"];
          priority = 1;
        };
        crowdsec-ui = {
          rule = "Host(`${uiHost}`)";
          entryPoints = ["websecure"];
          service = "crowdsec-ui";
          tls = {
            certResolver = "letsencrypt";
            domains = [{main = uiHost;}];
          };
          priority = 1;
        };
        netbird-grpc = {
          rule = "Host(`${domain}`) && (PathPrefix(`/signalexchange.SignalExchange/`) || PathPrefix(`/management.ManagementService/`) || PathPrefix(`/management.ProxyService/`))";
          entryPoints = ["websecure"];
          service = "netbird-server-h2c";
          middlewares = ["netbird-anubis"];
          priority = 100;
        };
        # AppSec covers the API, so the backend router must not fall back to it.
        netbird-dashboard-api = {
          rule = "Host(`${domain}`) && (PathPrefix(`/api`) || PathPrefix(`/oauth2`))";
          entryPoints = ["websecure"];
          service = "netbird-server";
          middlewares = ["netbird-crowdsec" "netbird-anubis"];
          priority = 110;
        };
        netbird-backend = {
          rule = "Host(`${domain}`) && (PathPrefix(`/relay`) || PathPrefix(`/ws-proxy/`))";
          entryPoints = ["websecure"];
          service = "netbird-server";
          middlewares = ["netbird-anubis"];
          priority = 100;
        };
        # gatus runs on the podman bridge next to Traefik, so no tunnel hop is needed.
        uptime = {
          rule = "Host(`uptime.${constants.extDomain}`)";
          entryPoints = ["websecure"];
          service = "uptime";
          priority = 1;
        };
      };

      services = {
        netbird-anubis.loadBalancer.servers = [{url = "http://anubis-netbird:8080";}];
        netbird-dashboard.loadBalancer.servers = [{url = "http://netbird-dashboard:80";}];
        crowdsec-ui.loadBalancer.servers = [{url = "http://netbird-crowdsec-web-ui:3000";}];
        netbird-server.loadBalancer.servers = [{url = "http://netbird-server:80";}];
        netbird-server-h2c.loadBalancer.servers = [{url = "h2c://netbird-server:80";}];
        uptime.loadBalancer.servers = [{url = "http://anubis-uptime:8080";}];
      };
    };

    tcp = {
      # Traefik forwards the client address to the proxy as PROXY protocol v2.
      serversTransports.pp-v2.proxyProtocol.version = 2;

      # Every other ext name belongs to the proxy, which terminates its own TLS.
      # The NetBird host, gatus and the web UI are excluded, so their HTTP routers
      # above keep them.
      routers.proxy-passthrough = {
        entryPoints = ["websecure"];
        rule = "HostSNI(`*`) && !HostSNI(`${domain}`) && !HostSNI(`uptime.${constants.extDomain}`) && !HostSNI(`${uiHost}`)";
        service = "proxy-tls";
        tls.passthrough = true;
        priority = 1;
      };

      services.proxy-tls.loadBalancer = {
        servers = [{address = "netbird-proxy:8443";}];
        serversTransport = "pp-v2@file";
      };
    };
  };
in {
  sops.secrets."netbird/bunny.env" = {
    sopsFile = ../../../../secrets/eclair/traefik.env;
    format = "dotenv";
    key = "";
  };

  systemd.tmpfiles.settings."10-netbird-traefik" = {
    "${stateDir}".d = {mode = "0700";};
    "${stateDir}/letsencrypt".d = {mode = "0700";};
    # Traefik downloads the bouncer plugin here at start.
    "${stateDir}/plugins".d = {mode = "0700";};
    # Traefik refuses an acme.json that other users can read.
    "${stateDir}/letsencrypt/acme.json".f = {mode = "0600";};
  };

  systemd.services."podman-netbird-traefik" = {
    # Only the key file must exist at start; a first image pull must not hold the edge.
    wants = ["netbird-crowdsec-env.service"];
    after = ["netbird-crowdsec-env.service"];
    serviceConfig = {
      CPUWeight = 800;
      IOWeight = 800;
    };
  };

  virtualisation.oci-containers.containers.netbird-traefik = {
    image = "docker.io/library/traefik:v3.8.3@sha256:1b619d8d1a5b81c0669c88bb131d09e8fbf578f5105e6d4bc516121ef7db0a09";
    volumes = [
      "${staticConfig}:/etc/traefik/traefik.yaml:ro"
      "${dynamicConfig}:/etc/traefik/dynamic.yaml:ro"
      "${stateDir}/letsencrypt:/letsencrypt"
      "${stateDir}/plugins:/plugins-storage"
      "${constants.netbirdCrowdsecKeys}:/crowdsec:ro"
    ];
    ports = ["80:80" "443:443"];
    environmentFiles = [config.sops.secrets."netbird/bunny.env".path];
    cmd = ["--configFile=/etc/traefik/traefik.yaml"];
    extraOptions = [
      # The server trusts this address, and the proxy checks the PROXY header source.
      "--ip=${constants.proxyEdgeIp}"
      "--memory=192m"
    ];
    log-driver = "journald";
  };
}
