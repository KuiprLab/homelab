{
  config,
  lib,
  pkgs,
  ...
}: let
  constants = import ../../../flake/_constants.nix;

  domain = "netbird.${constants.extDomain}";

  stateDir = "/var/lib/opentofu/netbird";

  # The names the cluster serves internally; the same list feeds the LAN DNS.
  intHosts = builtins.filter (n: lib.hasSuffix ".${constants.intDomain}" n) constants.lanNames;

  # One entry adds a resource and a reverse proxy service.
  proxyServices = {
    beszel = {
      resource = "beszel-hub";
      host = "beszel-hub.monitoring.svc.cluster.local";
      port = 8090;
    };
    gotify = {
      resource = "gotify";
      host = "gotify.monitoring.svc.cluster.local";
      port = 80;
    };
    igotify = {
      resource = "igotify";
      host = "igotify.monitoring.svc.cluster.local";
      port = 8080;
    };
    id = {
      resource = "pocket-id";
      host = "pocket-id.auth.svc.cluster.local";
      port = 1411;
    };
  };

  # Generated, so every list keeps one source in _constants.nix.
  tfvars = pkgs.writeText "netbird.auto.tfvars.json" (builtins.toJSON {
    inherit domain;
    ext_domain = constants.extDomain;
    int_hosts = intHosts;
    proxy_services = proxyServices;
  });

  # sops copies the dotenv file whole, so the prefix comes off here.
  tofu = pkgs.writeShellScriptBin "netbird-tofu" ''
    set -eu
    NB_PAT="$(sed -n 's/^NB_PAT=//p' ${config.sops.secrets."netbird/pat".path})"
    [ -n "$NB_PAT" ] || { echo "no NB_PAT in the secret" >&2; exit 1; }
    export NB_PAT
    exec ${lib.getExe pkgs.opentofu} -chdir=${stateDir} "$@"
  '';
in {
  # The account config outlives a deploy, so the token comes from sops.
  sops.secrets."netbird/pat" = {
    sopsFile = ../../../../secrets/eclair/netbird.env;
    format = "dotenv";
    key = "";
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
        mkdir -p ${stateDir}
        rm -f ${stateDir}/*.tf ${stateDir}/*.tfvars ${stateDir}/*.tfvars.json
        cp ${./tofu}/*.tf ${stateDir}/
        cp ${tfvars} ${stateDir}/netbird.auto.tfvars.json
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
