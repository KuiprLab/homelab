_: {
  flake.eclairNixosModules.anubis = {
    config,
    pkgs,
    ...
  }: let
    anubis = import ../../_anubis.nix;
    inherit (anubis) constants;

    policyFile = pkgs.writeText "anubis-botPolicies.yaml" anubis.policy;

    commonEnv = {
      BIND = ":8080";
      # Same domain and key as the cluster instances, so one challenge covers all ext hosts.
      COOKIE_DOMAIN = constants.extDomain;
      COOKIE_EXPIRATION_TIME = "1h";
      POLICY_FNAME = "/etc/anubis/botPolicies.yaml";
      SERVE_ROBOTS_TXT = "false";
    };
  in {
    sops.secrets."anubis/env" = {
      sopsFile = ../../../secrets/eclair/anubis.env;
      format = "dotenv";
      key = "";
      restartUnits = ["podman-anubis-netbird.service" "podman-anubis-uptime.service"];
    };

    virtualisation.oci-containers.containers = {
      anubis-uptime = {
        inherit (anubis) image;
        environment =
          commonEnv
          // {
            TARGET = "http://gatus:8080";
            REDIRECT_DOMAINS = "uptime.${constants.extDomain}";
          };
        environmentFiles = [config.sops.secrets."anubis/env".path];
        volumes = ["${policyFile}:/etc/anubis/botPolicies.yaml:ro"];
        dependsOn = ["gatus"];
        extraOptions = ["--ip=10.88.0.8" "--memory=128m"];
        log-driver = "journald";
      };

      anubis-netbird = {
        inherit (anubis) image;
        environment =
          commonEnv
          // {
            # A space disables proxying so Traefik can use Anubis as forwardAuth.
            TARGET = " ";
            PUBLIC_URL = "https://netbird.${constants.extDomain}";
            REDIRECT_DOMAINS = "netbird.${constants.extDomain}";
          };
        environmentFiles = [config.sops.secrets."anubis/env".path];
        volumes = ["${policyFile}:/etc/anubis/botPolicies.yaml:ro"];
        extraOptions = ["--ip=10.88.0.6" "--memory=128m"];
        log-driver = "journald";
      };
    };

    systemd.services."podman-netbird-traefik" = {
      wants = ["podman-anubis-netbird.service" "podman-anubis-uptime.service"];
      after = ["podman-anubis-netbird.service" "podman-anubis-uptime.service"];
    };
  };
}
