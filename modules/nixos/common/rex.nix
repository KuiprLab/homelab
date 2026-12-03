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
      # SSH is the only transport: sshd forwards to the Unix socket, so rex
      # binds nothing on the network.
      services.rex = {
        enable = true;
        inherit (cfg) user;
        allowAnonymous = false;
      };
    };
  };
}
