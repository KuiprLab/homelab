{
  config,
  lib,
  pkgs,
  ...
}: let
  constants = import ../../../flake/_constants.nix;

  domain = "netbird.${constants.extDomain}";
  zone = "k8s.${constants.intDomain}";

  stateDir = "/var/lib/opentofu/netbird";

  # Generated, so the zone and the name keep one source in _constants.nix.
  tfvars = pkgs.writeText "netbird.auto.tfvars" ''
    domain     = "${domain}"
    ext_domain = "${constants.extDomain}"
    zone       = "${zone}"
  '';

  # `just tofu plan` runs this over ssh, so the token stays on the host.
  tofu = pkgs.writeShellScriptBin "netbird-tofu" ''
    set -eu
    export NB_PAT="$(cat ${config.sops.secrets."netbird/pat".path})"
    exec ${lib.getExe pkgs.opentofu} -chdir=${stateDir} "$@"
  '';
in {
  # The account config outlives a deploy, so the token comes from sops.
  sops.secrets."netbird/pat" = {
    sopsFile = ../../../../secrets/eclair/netbird.env;
    format = "dotenv";
    key = "NB_PAT";
  };

  environment.systemPackages = [pkgs.opentofu tofu];

  # eclair has no hairpin NAT, so the host reaches the API through the bridge.
  networking.extraHosts = "10.88.0.2 ${domain}";

  systemd = {
    tmpfiles.settings."10-netbird-tofu" = {
      "${stateDir}".d = {mode = "0700";};
    };

    services.netbird-tofu = {
      description = "Apply the NetBird account configuration";
      wantedBy = ["multi-user.target"];
      requires = ["podman-netbird-server.service"];
      after = ["podman-netbird-server.service" "network-online.target"];
      wants = ["network-online.target"];
      serviceConfig = {
        Type = "oneshot";
        WorkingDirectory = stateDir;
      };
      script = ''
        set -eu
        umask 077
        # tofu init writes beside the config, and the store is read only.
        cp ${./tofu}/*.tf ${stateDir}/
        cp ${tfvars} ${stateDir}/netbird.auto.tfvars
        ${tofu}/bin/netbird-tofu init -input=false
        ${tofu}/bin/netbird-tofu apply -auto-approve -input=false
      '';
    };

    timers.netbird-tofu = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "5min";
        OnUnitActiveSec = "1h";
      };
    };
  };
}
