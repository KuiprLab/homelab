{
  self,
  inputs,
  lib,
  ...
}: {
  options.flake.eclairNixosModules = lib.mkOption {
    type = lib.types.attrsOf lib.types.raw;
    default = {};
  };

  config.flake.nixosConfigurations.eclair = import ../_mkHost.nix {
    inherit self inputs;
    system = "x86_64-linux";
    modules = lib.attrValues (lib.filterAttrs (_: m: m != {}) self.eclairNixosModules);
    inherit (self) hostModules;
  };
}
