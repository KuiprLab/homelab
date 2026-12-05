{inputs, ...}: {
  flake.hostModules.rex = {
    config,
    lib,
    ...
  }: let
    cfg = config.homelab.rex;
  in {
    imports = [inputs.rex.nixosModules.default];

    config = lib.mkIf cfg.enable {
      sops.secrets."rex-tailscale-authkey" = {
        inherit (cfg) sopsFile;
        format = "yaml";
        key = "TS_AUTHKEY";
        owner = "root";
        restartUnits = ["rex.service"];
      };

      # A host tailscaled would add 100.64.0.0/10 routes that clash with netbird,
      # so rex embeds its own tailnet node (tsnet).
      services.rex = {
        enable = true;
        inherit (cfg) user;
        allowAnonymous = false;
        tailscale = {
          enable = true;
          inherit (cfg) hostname;
          authKeyFile = config.sops.secrets."rex-tailscale-authkey".path;
        };
      };
    };
  };
}
