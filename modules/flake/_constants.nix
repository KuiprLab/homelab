let
  baseDomain = "kuipr.de";
  lanIp = "192.168.0.85";
in {
  inherit baseDomain lanIp;

  intDomain = "int.${baseDomain}";
  extDomain = "ext.${baseDomain}";
  idDomain = "id.ext.${baseDomain}";

  # Every name the cluster serves. The LAN answers them with the node address, or a
  # request would leave and re-enter through the tunnel. Technitium wildcards
  # intDomain and keeps one authoritative zone per other name, so it never claims
  # the whole ext zone and NXDOMAINs the names eclair answers.
  lanNames =
    [
      "aurral.int.${baseDomain}"
      "koito.int.${baseDomain}"
      "octo-fiesta.int.${baseDomain}"
      "scrobble.int.${baseDomain}"
      "paperless.int.${baseDomain}"
      "technitium.int.${baseDomain}"
      "unifi.int.${baseDomain}"
      "has.int.${baseDomain}"
      "music.ext.${baseDomain}"
      "cdn.ext.${baseDomain}"
      "crowdsec.ext.${baseDomain}"
    ]
    ++ map (service: "${service}.ext.${baseDomain}") (builtins.attrNames (import ../_extServices.nix).services);

  lanInterface = "enp0s31f6";
  lanGateway = "192.168.0.1";
  lanNetmask = "255.255.255.0";
  lanPrefixLength = 24;
  lanDhcpStart = "192.168.0.2";
  lanDhcpEnd = "192.168.0.254";

  proxySubnet = "10.89.0.0/24";
  proxyDynamicRange = "10.89.0.128/25";
  proxyGateway = "10.89.0.1";
  podmanBridgeGateway = "10.88.0.1";

  orgId = "kuiprde";
  orgName = "kuipr.de";
  orgSubnet = "100.90.128.0/20";
  orgUtilitySubnet = "100.96.128.0/20";
  apiUrl = "http://127.0.0.1:3000/api/v1";
  oidcIssuer = "https://id.ext.${baseDomain}";

  eclairAddress = "46.38.236.192";
}
