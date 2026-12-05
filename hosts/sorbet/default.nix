{
  self,
  inputs,
  lib,
  config,
  ...
}: let
  constants = config.flake.constants;

  nodeHostModules = removeAttrs self.hostModules ["podman"];

  mkSorbet = system: modules:
    inputs.nixpkgs.lib.nixosSystem {
      inherit system;
      modules =
        [
          self.nixosModules.sorbetConfiguration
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
        ++ lib.attrValues (lib.filterAttrs (_: m: m != {}) nodeHostModules)
        ++ modules;
    };
in {
  flake.nixosConfigurations = {
    sorbet = mkSorbet "x86_64-linux" [
      self.nixosModules.sorbetHardwareConfiguration
      ./_k3s.nix
      (import ./_flux.nix {env = "prod";})
      ./_btrfs-snapshots.nix
      (import ./_impermanence.nix {inherit inputs;})
      (import ./_technitium.nix {inherit constants;})
      ./_power.nix
      ./_fans.nix
      ./_leds.nix
      (import ./_network.nix {inherit constants;})
    ];

    # aarch64-linux: the OrbStack VM on the workstation.
    sorbet-dev = mkSorbet "aarch64-linux" [
      ./_k3s.nix
      (import ./_flux.nix {env = "dev";})
      ./_dev.nix
      # Same persistence layout as sorbet, so the VM proves the bind mounts work
      # before the node that matters switches over.
      (import ./_impermanence.nix {inherit inputs;})
    ];
  };
}
