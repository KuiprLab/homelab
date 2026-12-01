{config, ...}: let
  constants = config.flake.constants;
in {
  imports = [
    (import ./_server.nix {inherit constants;})
    (import ./_newt.nix {inherit constants;})
  ];
}
