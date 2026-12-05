{
  config,
  lib,
  pkgs,
  ...
}: let
  constants = import ../../../flake/_constants.nix;

  stateDir = "/var/lib/traefik";
  netbird = "netbird.${constants.extDomain}";
  ext = lib.replaceStrings ["."] ["\\."] constants.extDomain;

  # Hosts Traefik still terminates. Each leaves this list once its service exists.
  httpHosts = [
    netbird
    "id.${constants.extDomain}"
    "gotify.${constants.extDomain}"
    "igotify.${constants.extDomain}"
    "beszel.${constants.extDomain}"
  ];

  traefikStatic = (pkgs.formats.yaml {}).generate "traefik.yml" {
    global = {
      checkNewVersion = false;
      sendAnonymousUsage = false;
    };

    log.level = "INFO";
    accessLog = {};

    entryPoints = {
      web = {
        address = ":80";
        http.redirections.entryPoint = {
          to = "websecure";
          scheme = "https";
          permanent = true;
        };
      };
      websecure = {
        address = ":443";
        # gRPC signal streams outlive the 60s default.
        transport.respondingTimeouts.readTimeout = 0;
        http.tls = {
          certResolver = "letsencrypt";
          # DNS-01 needs the names spelled out before a certificate is asked for.
          domains = [
            {
              main = constants.extDomain;
              sans = ["*.${constants.extDomain}"];
            }
          ];
        };
      };
    };

    providers.file.filename = "/etc/traefik/dynamic.yml";

    certificatesResolvers.letsencrypt.acme = {
      email = "62436912+frostplexx@users.noreply.github.com";
      storage = "${stateDir}/acme.json";
      dnsChallenge = {
        provider = "bunny";
        resolvers = ["1.1.1.1:53" "9.9.9.9:53"];
      };
    };
  };

  traefikDynamic = (pkgs.formats.yaml {}).generate "dynamic.yml" {
    http = {
      routers = {
        netbird-dashboard = {
          rule = "Host(`${netbird}`)";
          service = "netbird-dashboard";
          priority = 1;
        };
        # The auth service and the management API run in netbird-server, not the dashboard.
        netbird-api = {
          rule = "Host(`${netbird}`) && (PathPrefix(`/api`) || PathPrefix(`/oauth2`))";
          service = "netbird-server";
          priority = 110;
        };
        netbird-grpc = {
          rule = "Host(`${netbird}`) && (PathPrefix(`/signalexchange.SignalExchange/`) || PathPrefix(`/management.ManagementService/`) || PathPrefix(`/management.ProxyService/`))";
          service = "netbird-server-h2c";
          priority = 100;
        };
        netbird-backend = {
          rule = "Host(`${netbird}`) && (PathPrefix(`/relay`) || PathPrefix(`/ws-proxy/`))";
          service = "netbird-server";
          priority = 100;
        };
        # Every other ext name lives behind the cluster edge. netbird is excluded
        # by rule: priority 0 means "derive it from the rule", so a bare regex
        # would outrank the dashboard router.
        ext-edge = {
          rule = "HostRegexp(`^[a-z0-9-]+\\.${ext}$`) && !Host(`${netbird}`)";
          service = "cluster-edge";
        };
      };

      serversTransports.cluster-edge.insecureSkipVerify = true;

      services = {
        netbird-dashboard.loadBalancer.servers = [{url = "http://netbird-dashboard:80";}];
        netbird-server.loadBalancer.servers = [{url = "http://netbird-server:80";}];
        netbird-server-h2c.loadBalancer.servers = [{url = "h2c://netbird-server:80";}];
        cluster-edge.loadBalancer = {
          servers = [{url = "https://192.168.0.85:443";}];
          serversTransport = "cluster-edge@file";
        };
      };
    };

    tcp = {
      # The proxy manages its own certificates, so Traefik must not terminate.
      serversTransports.pp-v2.proxyProtocol.version = 2;
      routers.proxy-passthrough = {
        entryPoints = ["websecure"];
        # Every ext name goes to the proxy, except the hosts Traefik still serves.
        # Drop a name from httpHosts when its service exists.
        rule = lib.concatStringsSep " && " (
          ["HostSNI(`*`)"]
          ++ map (host: "!HostSNI(`${host}`)") httpHosts
        );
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
  sops.secrets."traefik" = {
    sopsFile = ../../../../secrets/eclair/traefik.env;
    format = "dotenv";
    key = "";
    owner = "root";
  };

  systemd.tmpfiles.settings."10-traefik" = {
    "${stateDir}".d = {mode = "0700";};
    # Traefik refuses an acme.json that other users can read.
    "${stateDir}/acme.json".f = {mode = "0600";};
  };

  systemd.services."podman-traefik".serviceConfig = {
    CPUWeight = 800;
    IOWeight = 800;
  };

  virtualisation.oci-containers.containers.traefik = {
    image = "docker.io/library/traefik:v3.8.0@sha256:00c9734983e74ae35a1fc18eaee9e9da13f3dde95c4e45b3b8c3b60e0dbd2d17";
    volumes = [
      "${traefikStatic}:/etc/traefik/traefik.yml:ro"
      "${traefikDynamic}:/etc/traefik/dynamic.yml:ro"
      "${stateDir}:${stateDir}"
    ];
    ports = ["80:80" "443:443"];
    cmd = ["--configFile=/etc/traefik/traefik.yml"];
    extraOptions = [
      "--env-file=${config.sops.secrets."traefik".path}"
      # The proxy resolves netbird.ext through it; a fixed address survives a restart.
      "--ip=10.88.0.2"
      "--memory=160m"
    ];
    log-driver = "journald";
  };
}
