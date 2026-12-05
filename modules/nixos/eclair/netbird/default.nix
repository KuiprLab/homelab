_: {
  flake.eclairNixosModules.netBird = {
    imports = [
      ./_dashboard.nix
      ./_server.nix
    ];
  };
}
