_: let
  beszel = import ../../_beszel.nix;
in {
  flake.eclairNixosModules.beszelAgent = {
    config,
    lib,
    pkgs,
    ...
  }: {
    sops.secrets."beszel/agent" = {
      sopsFile = ../../../secrets/eclair/beszel-agent;
      format = "binary";
      key = "";
      owner = "root";
    };

    services.beszel.agent = {
      enable = true;
      environmentFile = null;
    };

    # The sops file carries the token. The hub URL and key come from the shared
    # config and are read last, so a stale copy in the file cannot win.
    systemd.services.beszel-agent.serviceConfig.EnvironmentFile = lib.mkForce [
      config.sops.secrets."beszel/agent".path
      (pkgs.writeText "beszel-hub.env" ''
        HUB_URL=https://${beszel.host}
        KEY=${beszel.key}
      '')
    ];
  };
}
