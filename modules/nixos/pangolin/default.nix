{config, ...}: let
  constants = config.flake.constants;
in {
  imports = [
    (import ./_node.nix {inherit constants;})
    (import ./_newt.nix {inherit constants;})
  ];
}
