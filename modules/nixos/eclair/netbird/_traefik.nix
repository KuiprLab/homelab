{
  config,
  pkgs,
  ...
}: let
  constants = import ../../../flake/_constants.nix;

  domain = "netbird.${constants.extDomain}";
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
        # The proxy answers its own ACME challenge behind the passthrough router.
        allowACMEByPass = true;
        http = {
          aliasHeadersStrategy = "delete";
          tls.certResolver = "letsencrypt";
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

    serversTransport.forwardingTimeouts = {
      responseHeaderTimeout = "0s";
      idleConnTimeout = "0s";
    };

    experimental.plugins.bouncer = {
      moduleName = "github.com/maxlerebourg/crowdsec-bouncer-traefik-plugin";
      version = "v1.7.1";
    };

    certificatesResolvers.letsencrypt.acme = {
      inherit email;
      storage = "/letsencrypt/acme.json";
      tlsChallenge = {};
    };
  };

  dynamicConfig = (pkgs.formats.yaml {}).generate "traefik-dynamic.yaml" {
    http = {
      routers = {
        netbird-dashboard = {
          rule = "Host(`${domain}`)";
          entryPoints = ["websecure"];
          service = "netbird-dashboard";
          middlewares = ["netbird-dashboard-crowdsec"];
          priority = 1;
        };
        # The auth service and the management API run in netbird-server, not the dashboard.
        netbird-api = {
          rule = "Host(`${domain}`) && (PathPrefix(`/api`) || PathPrefix(`/oauth2`))";
          entryPoints = ["websecure"];
          service = "netbird-server";
          middlewares = ["netbird-dashboard-crowdsec"];
          priority = 110;
        };
        netbird-grpc = {
          rule = "Host(`${domain}`) && (PathPrefix(`/signalexchange.SignalExchange/`) || PathPrefix(`/management.ManagementService/`) || PathPrefix(`/management.ProxyService/`))";
          entryPoints = ["websecure"];
          service = "netbird-server-h2c";
          priority = 100;
        };
        netbird-backend = {
          rule = "Host(`${domain}`) && (PathPrefix(`/relay`) || PathPrefix(`/ws-proxy/`))";
          entryPoints = ["websecure"];
          service = "netbird-server";
          priority = 100;
        };
      };

      middlewares.netbird-dashboard-crowdsec.plugin.bouncer = {
        enabled = true;
        crowdsecMode = "stream";
        crowdsecLapiScheme = "http";
        crowdsecLapiHost = "netbird-crowdsec:8080";
        # The bouncer key comes from sops, so the middleware names a file.
        crowdsecLapiKeyFile = "/run/secrets/crowdsec-lapi-key";
        crowdsecAppsecEnabled = true;
        crowdsecAppsecHost = "netbird-crowdsec:7422";
        crowdsecAppsecFailureBlock = true;
        crowdsecAppsecUnreachableBlock = true;
      };

      services = {
        netbird-dashboard.loadBalancer.servers = [{url = "http://netbird-dashboard:80";}];
        netbird-server.loadBalancer.servers = [{url = "http://netbird-server:80";}];
        netbird-server-h2c.loadBalancer.servers = [{url = "h2c://netbird-server:80";}];
      };
    };

    tcp = {
      # Traefik forwards the client address to the proxy as PROXY protocol v2.
      serversTransports.pp-v2.proxyProtocol.version = 2;

      # Every other ext name belongs to the proxy, which terminates its own TLS.
      # The NetBird host is excluded, so the routers above keep it.
      routers.proxy-passthrough = {
        entryPoints = ["websecure"];
        rule = "HostSNI(`*`) && !HostSNI(`${domain}`)";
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
  systemd.tmpfiles.settings."10-netbird-traefik" = {
    "${stateDir}".d = {mode = "0700";};
    "${stateDir}/letsencrypt".d = {mode = "0700";};
    # Traefik refuses an acme.json that other users can read.
    "${stateDir}/letsencrypt/acme.json".f = {mode = "0600";};
  };

  systemd.services."podman-netbird-traefik".serviceConfig = {
    CPUWeight = 800;
    IOWeight = 800;
  };

  virtualisation.oci-containers.containers.netbird-traefik = {
    image = "docker.io/library/traefik:v3.7.18@sha256:9c437ac4f09ce6f4980a8544902d3475fdf70a1a7c578729581d2535dfa7d635";
    volumes = [
      "${staticConfig}:/etc/traefik/traefik.yaml:ro"
      "${dynamicConfig}:/etc/traefik/dynamic.yaml:ro"
      "${stateDir}/letsencrypt:/letsencrypt"
      "${config.sops.secrets."crowdsec/lapi-key".path}:/run/secrets/crowdsec-lapi-key:ro"
    ];
    ports = ["80:80" "443:443"];
    cmd = ["--configFile=/etc/traefik/traefik.yaml"];
    # The plugin blocks traffic until its first sync with the LAPI.
    dependsOn = ["netbird-crowdsec"];
    extraOptions = [
      # The server trusts this address, and the proxy checks the PROXY header source.
      "--ip=10.88.0.2"
      "--memory=192m"
    ];
    log-driver = "journald";
  };
}
