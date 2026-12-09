_: {
  flake.eclairNixosModules.gatus = {pkgs, ...}: let
    constants = import ../../flake/_constants.nix;

    configFile = (pkgs.formats.yaml {}).generate "gatus-config.yaml" {
      storage = {
        type = "sqlite";
        path = "/data/data.db";
      };
      endpoints = [
        {
          name = "gotify";
          url = "https://gotify.${constants.extDomain}";
          interval = "5m";
          conditions = ["[STATUS] == 200"];
        }
      ];
    };
  in {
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
    };
  };
}
