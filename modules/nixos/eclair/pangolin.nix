{config, ...}: let
  constants = config.flake.constants;
in {
  flake.eclairNixosModules.pangolin = {
    config,
    lib,
    pkgs,
    ...
  }: let

    # Source for all this shit: https://docs.pangolin.net/self-host/manual/podman-quadlets#prerequisites
    domain = "pangolin.${constants.extDomain}";

    stateDir = "/var/lib/pangolin";
    configFile = "${stateDir}/config.yml";

    # One vCPU: a comin build must not starve the public edge.
    edgePriority = {
      CPUWeight = 800;
      IOWeight = 800;
    };

    secretName = "pangolin";

    # sops-nix ignores `key` for dotenv files, so the file holds every variable and the
    # unit reads SERVER_SECRET from the environment.
    appConfig = (pkgs.formats.yaml {}).generate "pangolin-config.yml" {
      gerbil = {
        start_port = 51820;
        base_endpoint = domain;
      };
      app = {
        dashboard_url = "https://${domain}";
        log_level = "info";
        telemetry.anonymous_usage = true;
      };
      domains.domain1.base_domain = constants.extDomain;
      server = {
        secret = "__SERVER_SECRET__";
        cors = {
          origins = ["https://${domain}"];
          methods = ["GET" "POST" "PUT" "DELETE" "PATCH"];
          allowed_headers = ["X-CSRF-Token" "Content-Type"];
          credentials = false;
        };
      };
      flags = {
        require_email_verification = false;
        disable_signup_without_invite = true;
        disable_user_create_org = false;
        allow_raw_resources = true;
      };
    };

    renderConfig = pkgs.writeShellScript "pangolin-config" ''
      set -euo pipefail
      umask 077
      ${pkgs.gnused}/bin/sed -e "s|__SERVER_SECRET__|''${SERVER_SECRET}|" ${appConfig} > ${configFile}
    '';

    traefikStatic = (pkgs.formats.yaml {}).generate "traefik_config.yml" {
      api = {
        insecure = true;
        dashboard = true;
      };
      providers = {
        http = {
          endpoint = "http://localhost:3001/api/v1/traefik-config";
          pollInterval = "5s";
        };
        file.filename = "/etc/traefik/dynamic_config.yml";
      };
      experimental.plugins.badger = {
        moduleName = "github.com/fosrl/badger";
        version = "v1.8.0";
      };
      log = {
        level = "INFO";
        format = "common";
        maxSize = 100;
        maxBackups = 3;
        maxAge = 3;
        compress = true;
      };
      certificatesResolvers.letsencrypt.acme = {
        dnsChallenge = {
          provider = "bunny";
          resolvers = ["1.1.1.1:53" "8.8.8.8:53"];
        };
        storage = "/letsencrypt/acme.json";
        caServer = "https://acme-v02.api.letsencrypt.org/directory";
      };
      entryPoints = {
        web.address = ":80";
        websecure = {
          address = ":443";
          transport.respondingTimeouts.readTimeout = "30m";
          http = {
            tls.certResolver = "letsencrypt";
            encodedCharacters = {
              allowEncodedSlash = true;
              allowEncodedQuestionMark = true;
            };
          };
        };
      };
      serversTransport.insecureSkipVerify = true;
      ping.entryPoint = "web";
    };

    hostRule = "Host(`${domain}`)";

    traefikDynamic = (pkgs.formats.yaml {}).generate "dynamic_config.yml" {
      http = {
        middlewares = {
          badger.plugin.badger.disableForwardAuth = true;
          redirect-to-https.redirectScheme.scheme = "https";
        };
        routers = {
          main-app-router-redirect = {
            rule = hostRule;
            service = "next-service";
            entryPoints = ["web"];
            middlewares = ["redirect-to-https" "badger"];
          };
          next-router = {
            rule = "${hostRule} && !PathPrefix(`/api/v1`)";
            service = "next-service";
            entryPoints = ["websecure"];
            middlewares = ["badger"];
            tls.certResolver = "letsencrypt";
          };
          api-router = {
            rule = "${hostRule} && PathPrefix(`/api/v1`)";
            service = "api-service";
            entryPoints = ["websecure"];
            middlewares = ["badger"];
            tls.certResolver = "letsencrypt";
          };
          ws-router = {
            rule = hostRule;
            service = "api-service";
            entryPoints = ["websecure"];
            middlewares = ["badger"];
            tls.certResolver = "letsencrypt";
          };
        };
        services = {
          next-service.loadBalancer.servers = [{url = "http://localhost:3002";}];
          api-service.loadBalancer.servers = [{url = "http://localhost:3000";}];
        };
      };
      tcp.serversTransports = {
        pp-transport-v1.proxyProtocol.version = 1;
        pp-transport-v2.proxyProtocol.version = 2;
      };
    };
  in {
    sops.secrets.${secretName} = {
      sopsFile = ../../../secrets/eclair/pangolin.env;
      format = "dotenv";
      key = "";
      owner = "root";
    };

    boot.kernelModules = ["wireguard"];

    systemd = {
      tmpfiles.settings."10-pangolin" =
        lib.genAttrs [
          stateDir
          "${stateDir}/db"
          "${stateDir}/letsencrypt"
          "${stateDir}/gerbil"
          "${stateDir}/traefik-logs"
        ] (_: {
          d = {
            user = "root";
            group = "root";
            mode = "0750";
          };
        });

      # The four containers share one network namespace, so every service reaches the
      # others on localhost. The pod publishes the host ports; the containers do not.
      services = {
        pangolin-pod = {
          description = "Podman pod for the Pangolin stack";
          wantedBy = ["multi-user.target"];
          wants = ["network-online.target"];
          after = ["network-online.target"];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            ExecStart = "${pkgs.podman}/bin/podman pod create --name pangolin --publish 80:80 --publish 443:443 --publish 51820:51820/udp --publish 21820:21820/udp";
            ExecStop = "${pkgs.podman}/bin/podman pod rm --force --ignore pangolin";
          };
        };

        "podman-pangolin" = {
          requires = ["sops-install-secrets.service" "pangolin-pod.service"];
          after = ["sops-install-secrets.service" "pangolin-pod.service"];
          serviceConfig = {
            inherit (edgePriority) CPUWeight IOWeight;
            EnvironmentFile = config.sops.secrets.${secretName}.path;
            ExecStartPre = renderConfig;
          };
        };

        "podman-gerbil".serviceConfig = {
          inherit (edgePriority) CPUWeight IOWeight;
        };

        "podman-traefik" = {
          requires = ["sops-install-secrets.service"];
          after = ["sops-install-secrets.service"];
          serviceConfig = {
            inherit (edgePriority) CPUWeight IOWeight;
            EnvironmentFile = config.sops.secrets.${secretName}.path;
          };
        };
      };
    };

    virtualisation.oci-containers = {
      backend = "podman";
      containers = {
        pangolin = {
          image = "docker.io/fosrl/pangolin:ee-latest";
          volumes = [
            "${configFile}:/app/config/config.yml:ro"
            "${stateDir}/db:/app/config/db"
          ];
          extraOptions = ["--pod=pangolin"];
          log-driver = "journald";
        };
        gerbil = {
          image = "docker.io/fosrl/gerbil:latest";
          volumes = ["${stateDir}/gerbil:/var/config"];
          cmd = [
            "--reachableAt=http://localhost:3004"
            "--generateAndSaveKeyTo=/var/config/key"
            "--remoteConfig=http://localhost:3001/api/v1/"
          ];
          extraOptions = [
            "--pod=pangolin"
            "--cap-add=NET_ADMIN"
            "--cap-add=SYS_MODULE"
          ];
          dependsOn = ["pangolin"];
          log-driver = "journald";
        };
        traefik = {
          image = "docker.io/library/traefik:latest";
          volumes = [
            "${traefikStatic}:/etc/traefik/traefik_config.yml:ro"
            "${traefikDynamic}:/etc/traefik/dynamic_config.yml:ro"
            "${stateDir}/letsencrypt:/letsencrypt"
            "${stateDir}/traefik-logs:/var/log/traefik"
          ];
          cmd = ["--configFile=/etc/traefik/traefik_config.yml"];
          extraOptions = [
            "--pod=pangolin"
            # lego reads BUNNY_API_KEY from the container environment; it arrives here
            # through the unit's EnvironmentFile, never through the Nix store.
            "--env=BUNNY_API_KEY"
          ];
          dependsOn = ["pangolin"];
          log-driver = "journald";
        };
      };
    };
  };
}
