_: {
  flake.eclairNixosModules.netBird = {
    imports = [
      ./_dashboard.nix
      ./_server.nix
      ./_traefik.nix
      ./_peer.nix
      ./_proxy.nix
    ];
  };
}
