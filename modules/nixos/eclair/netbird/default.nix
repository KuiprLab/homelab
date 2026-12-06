_: {
  flake.eclairNixosModules.netBird = {
    imports = [
      ./_dashboard.nix
      ./_proxy.nix
      ./_server.nix
      ./_traefik.nix
    ];
  };
}
