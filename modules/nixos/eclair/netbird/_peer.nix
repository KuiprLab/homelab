{config, ...}: let
  constants = import ../../../flake/_constants.nix;
in {
  # eclair must originate traffic to the cluster, so it joins the network it serves.
  sops.secrets."netbird" = {
    sopsFile = ../../../../secrets/eclair/netbird;
    format = "binary";
    key = "";
    owner = "root";
  };

  services.netbird.clients.eclair = {
    # Already open in hosts/eclair/configuration.nix.
    port = 51820;
    login = {
      enable = true;
      setupKeyFile = config.sops.secrets."netbird".path;
    };
    environment.NB_MANAGEMENT_URL = "https://netbird.${constants.extDomain}";
  };
}
