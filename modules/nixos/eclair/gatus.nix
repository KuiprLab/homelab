_: {
  flake.eclairNixosModules.gatus = {
    config,
    pkgs,
    ...
  }: let
    constants = import ../../flake/_constants.nix;

    host = "uptime.${constants.extDomain}";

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
      endpoints = [
        {
          name = "gotify";
          url = "https://gotify.${constants.extDomain}";
          interval = "5m";
          conditions = ["[STATUS] == 200"];
          # Gatus ignores default-alert unless the endpoint names the type.
          alerts = [{type = "gotify";}];
        }
      ];
    };
  in {
    sops.secrets."gatus/env" = {
      sopsFile = ../../../secrets/eclair/gatus.env;
      format = "dotenv";
      key = "";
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
