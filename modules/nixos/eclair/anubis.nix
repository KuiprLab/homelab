_: {
  flake.eclairNixosModules.anubis = {pkgs, ...}: let
    anubis = import ../../_anubis.nix;
    inherit (anubis) constants;

    policyFile = pkgs.writeText "anubis-botPolicies.yaml" anubis.policy;

    commonEnv = {
      BIND = ":8080";
      COOKIE_EXPIRATION_TIME = "1h";
      POLICY_FNAME = "/etc/anubis/botPolicies.yaml";
      SERVE_ROBOTS_TXT = "false";
    };
  in {
    virtualisation.oci-containers.containers = {
      anubis-uptime = {
        inherit (anubis) image;
        environment =
          commonEnv
          // {
            TARGET = "http://gatus:8080";
            REDIRECT_DOMAINS = "uptime.${constants.extDomain}";
          };
        volumes = ["${policyFile}:/etc/anubis/botPolicies.yaml:ro"];
        dependsOn = ["gatus"];
        extraOptions = ["--memory=128m"];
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
        volumes = ["${policyFile}:/etc/anubis/botPolicies.yaml:ro"];
        extraOptions = ["--memory=128m"];
        log-driver = "journald";
      };
    };

    systemd.services."podman-netbird-traefik" = {
      wants = ["podman-anubis-netbird.service" "podman-anubis-uptime.service"];
      after = ["podman-anubis-netbird.service" "podman-anubis-uptime.service"];
    };
  };
}
