_: {
  flake.eclairNixosModules.netBird = {
    imports = [
      ./_crowdsec.nix
      ./_dashboard.nix
      ./_proxy.nix
      ./_server.nix
      ./_traefik.nix
    ];
  };
}
