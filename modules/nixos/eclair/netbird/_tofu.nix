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
  intServices = import ../../../_intServices.nix;
  intHosts = map (name: "${name}.${constants.intDomain}") (builtins.attrNames intServices.services);

  # One entry adds a resource and a reverse proxy service; gatus reads the same list.
  extServices = import ../../../_extServices.nix;
  proxyServices =
    lib.mapAttrs (_: service: {
      inherit (service) resource;
      host = "${service.resource}-anubis.${service.namespace}.svc.cluster.local";
      port = extServices.anubisPort;
    })
    extServices.services;

  # Generated, so every list keeps one source in _constants.nix.
  tfvars = pkgs.writeText "netbird.auto.tfvars.json" (builtins.toJSON {
    inherit domain;
    ext_domain = constants.extDomain;
    int_hosts = intHosts;
    proxy_services = proxyServices;
  });

  # The provider has no exit node resource and drops settings fields the server resets.
  reconcile = pkgs.writeShellApplication {
    name = "netbird-reconcile";
    runtimeInputs = [pkgs.coreutils pkgs.curl pkgs.jq];
    text = builtins.readFile ./reconcile.sh;
  };

  # sops copies the dotenv file whole, so the prefix comes off here.
  tofu = pkgs.writeShellScriptBin "netbird-tofu" ''
    set -eu
    NB_PAT="$(sed -n 's/^NB_PAT=//p' ${config.sops.secrets."netbird/pat".path})"
    [ -n "$NB_PAT" ] || { echo "no NB_PAT in the secret" >&2; exit 1; }
    export NB_PAT
    exec ${lib.getExe pkgs.opentofu} -chdir=${stateDir} "$@"
  '';

  reconcileRun = pkgs.writeShellScriptBin "netbird-reconcile-run" ''
    set -eu
    NB_PAT="$(sed -n 's/^NB_PAT=//p' ${config.sops.secrets."netbird/pat".path})"
    [ -n "$NB_PAT" ] || { echo "no NB_PAT in the secret" >&2; exit 1; }
    export NB_PAT
    export NB_MANAGEMENT_URL="https://${domain}"
    exec ${reconcile}/bin/netbird-reconcile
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
  networking.extraHosts = "${constants.proxyEdgeIp} ${domain}";

  systemd = {
    tmpfiles.settings."10-netbird-tofu" = {
      "${stateDir}".d = {mode = "0700";};
    };

    services.netbird-tofu = {
      description = "Apply the NetBird account configuration";
      wantedBy = ["multi-user.target"];
      requires = ["podman-netbird-server.service"];
      after = ["podman-netbird-server.service" "podman-netbird-traefik.service" "network-online.target"];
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
        # The provider calls the public name, so an activation that restarts Traefik
        # at the same moment fails the first connect.
        attempt=0
        until ${tofu}/bin/netbird-tofu apply -auto-approve -input=false; do
          attempt=$((attempt + 1))
          [ "$attempt" -lt 5 ] || exit 1
          sleep 10
        done
        ${reconcileRun}/bin/netbird-reconcile-run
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
