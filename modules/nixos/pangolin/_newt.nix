{constants}: {
  flake.hostModules.newt = {
    config,
    lib,
    ...
  }: let
    cfg = config.homelab.pangolinSite;
    site = cfg.name;
    secret = "newt-${site}";
  in
    lib.mkIf cfg.enable {
      sops.secrets.${secret} = {
        sopsFile = cfg.newtSopsFile;
        format = "dotenv";
        key = "";
        owner = "root";
      };

      systemd.services."podman-newt".serviceConfig.EnvironmentFile =
        config.sops.secrets.${secret}.path;

      virtualisation.oci-containers.containers.newt = {
        image = "docker.io/fosrl/newt:1.20.1@sha256:03561e3f3d10b94ee7839318ae46e5acf8b4431550ea1d0e15666ab60caa2e43";
        cmd = [
          "--endpoint=https://${constants.dashboardDomain}"
          "--id=${constants.sites.${site}.niceId}"
        ];
        extraOptions = [
          "--network=host"
          "--env-host"
          "--env=PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
        ];
        log-driver = "journald";
      };
    };
}
