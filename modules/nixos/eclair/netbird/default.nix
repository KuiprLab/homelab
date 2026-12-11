_: {
  flake.eclairNixosModules.netBird = {
    imports = [
      ./_crowdsec.nix
      ./_dashboard.nix
      ./_monitor.nix
      ./_proxy.nix
      ./_server.nix
      ./_tofu.nix
      ./_traefik.nix
    ];
  };
}
