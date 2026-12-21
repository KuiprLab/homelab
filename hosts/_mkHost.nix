{
  self,
  inputs,
  system,
  modules,
  hostModules,
}: let
  lib = inputs.nixpkgs.lib;
in
  inputs.nixpkgs.lib.nixosSystem {
    inherit system;
    modules =
      [
        inputs.determinate.nixosModules.default
        inputs.sops-nix.nixosModules.sops
        {
          nixpkgs.config = {
            allowUnfree = true;
            allowBroken = false;
            allowUnsupportedSystem = false;
          };
        }
        {system.configurationRevision = self.rev or self.dirtyRev or null;}
      ]
      ++ lib.attrValues (lib.filterAttrs (_: m: m != {}) hostModules)
      ++ modules;
  }
