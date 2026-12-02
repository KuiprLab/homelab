{
  self,
  inputs,
  lib,
  ...
}: let
  collectModules = attrs: lib.attrValues (lib.filterAttrs (_n: v: v != {}) attrs);
in {
  options.flake.eclairNixosModules = lib.mkOption {
    type = lib.types.attrsOf lib.types.raw;
    default = {};
  };

  config.flake.nixosConfigurations.eclair = inputs.nixpkgs.lib.nixosSystem {
    system = "x86_64-linux";
    modules =
      [
        inputs.sops-nix.nixosModules.sops
        inputs.determinate.nixosModules.default
        {
          nixpkgs.config = {
            allowUnfree = true;
            allowBroken = false;
          };

          # The pinned crowdsec module has no doc.md, so nixos-manual-html fails the redirect check.
          documentation.nixos.checkRedirects = false;
        }
        {system.configurationRevision = self.rev or self.dirtyRev or null;}
      ]
      ++ collectModules self.hostModules
      ++ collectModules self.eclairNixosModules;
  };
}
