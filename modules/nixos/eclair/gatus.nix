_: {
  flake.eclairNixosModules.gatus = {
    config,
    lib,
    pkgs,
    ...
  }: let
    constants = import ../../flake/_constants.nix;

    host = "uptime.${constants.extDomain}";

    # Everything eclair publishes: one name per proxy service, plus the two it serves
    # itself.
    extNames =
      map (service: "${service}.${constants.extDomain}") (builtins.attrNames (import ../../_extServices.nix).services)
      ++ [
        "netbird.${constants.extDomain}"
        host
      ];

    # The int names answer on the LAN address, which this host cannot route.
    intNames = builtins.filter (name: lib.hasSuffix ".${constants.intDomain}" name) constants.lanNames;

    # Forward auth answers 401 on every path it covers, so these checks use the health
    # route that the app publishes without a middleware.
    healthPath = {
      "koito.${constants.intDomain}" = "/api/v1/health";
      "scrobble.${constants.intDomain}" = "/healthz";
    };

    endpoint = {
      name,
      proxy ? false,
    }:
      {
        inherit name;
        url = "https://${name}${healthPath.${name} or ""}";
        interval = "5m";
        # A login redirect is healthy; only a real error fails the check.
        conditions = ["[STATUS] < 400"];
        # Gatus ignores default-alert unless the endpoint names the type.
        alerts = [{type = "gotify";}];
      }
      // lib.optionalAttrs proxy {
        client.proxy-url = "socks5://netbird-monitor:1080";
      };

    configFile = (pkgs.formats.yaml {}).generate "gatus-config.yaml" {
      storage = {
        type = "sqlite";
        path = "/data/data.db";
      };
      security.oidc = {
        issuer-url = "https://${constants.idDomain}";
        redirect-url = "https://${host}/authorization-code/callback";
        client-id = "gatus";
        # Gatus expands the environment inside the config, so the secret stays out of the store.
        client-secret = "\${GATUS_OIDC_CLIENT_SECRET}";
        scopes = ["openid"];
      };
      alerting.gotify = {
        server-url = "https://gotify.${constants.extDomain}";
        token = "\${GATUS_GOTIFY_TOKEN}";
        priority = 8;
        # Every endpoint that names the gotify type alerts with these thresholds.
        default-alert = {
          enabled = true;
          description = "endpoint is down";
          failure-threshold = 3;
          success-threshold = 2;
          send-on-resolved = true;
        };
      };
      endpoints =
        map (name: endpoint {inherit name;}) extNames
        ++ map (name:
          endpoint {
            inherit name;
            proxy = true;
          })
        intNames;
    };
  in {
    sops.secrets."gatus/env" = {
      sopsFile = ../../../secrets/eclair/gatus.env;
      format = "dotenv";
      key = "";
      restartUnits = ["podman-gatus.service"];
    };

    # Podman fails the bind mount when the source is missing, so tmpfiles owns it.
    systemd.tmpfiles.settings."10-gatus" = {
      "/var/lib/gatus".d = {mode = "0700";};
    };

    # The gatus image is FROM scratch, so it reads config/config.yaml from /.
    virtualisation.oci-containers.containers.gatus = {
      image = "docker.io/twinproduction/gatus:latest";
      volumes = [
        "/var/lib/gatus:/data"
        "${configFile}:/config/config.yaml:ro"
      ];
      environmentFiles = [config.sops.secrets."gatus/env".path];
    };
  };
}
