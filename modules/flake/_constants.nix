let
  baseDomain = "kuipr.de";
  lanIp = "192.168.0.85";
  intDomain = "int.${baseDomain}";
  extDomain = "ext.${baseDomain}";
  intServices = import ../_intServices.nix;
  extServices = import ../_extServices.nix;
in {
  inherit baseDomain lanIp intDomain extDomain;

  idDomain = "id.${extDomain}";

  # Every name the cluster serves. The LAN answers them with the node address, or a
  # request would leave and re-enter through the tunnel. Technitium wildcards
  # intDomain and keeps one authoritative zone per other name, so it never claims
  # the whole ext zone and NXDOMAINs the names eclair answers.
  lanNames =
    map (service: "${service}.${intDomain}") (builtins.attrNames intServices.services)
    ++ map (service: "${service}.${extDomain}") (builtins.attrNames extServices.services)
    ++ [
      "music.${extDomain}"
      "cdn.${extDomain}"
    ];

  lanInterface = "enp0s31f6";
  lanGateway = "192.168.0.1";
  lanNetmask = "255.255.255.0";
  lanPrefixLength = 24;
  lanDhcpStart = "192.168.0.2";
  lanDhcpEnd = "192.168.0.254";

  proxyEdgeIp = "10.88.0.2";
  netbirdCrowdsecKeys = "/var/lib/netbird-crowdsec/keys";

  eclairAddress = "46.38.236.192";
}
