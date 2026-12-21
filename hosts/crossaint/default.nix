{
  self,
  inputs,
  lib,
  ...
}: {
  options.flake.crossaintNixosModules = lib.mkOption {
    type = lib.types.attrsOf lib.types.raw;
    default = {};
  };

  config.flake.nixosConfigurations.crossaint = import ../_mkHost.nix {
    inherit self inputs;
    system = "x86_64-linux";
    modules = lib.attrValues self.crossaintNixosModules;
    inherit (self) hostModules;
  };
}
