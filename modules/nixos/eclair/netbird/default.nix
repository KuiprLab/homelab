_: {
  flake.eclairNixosModules.netBird = {
    imports = [
      ./_dashboard.nix
      ./_proxy.nix
      ./_server.nix
      ./_tofu.nix
      ./_traefik.nix
    ];
  };
}
