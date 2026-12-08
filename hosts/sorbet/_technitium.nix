{constants}: {
  config,
  lib,
  ...
}: let
  serverIp = constants.lanIp;
  zone = constants.intDomain;

  # Loopback logins block after failed attempts; use the LAN address.
  apiUrl = "http://${serverIp}:5380/api";

  # Names outside the int zone need a zone of their own; the int zone wildcards.
  extHosts =
    builtins.filter
    (name: !(lib.hasSuffix ".${constants.intDomain}" name))
    constants.lanNames;

  blocklists = [
    "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts"
    "https://big.oisd.nl"
  ];

  settings = {
    dnsServerDomain = "sorbet.${constants.baseDomain}";
    # Never bind 0.0.0.0: other DNS holders can sit on :53 of a bridge.
    dnsServerLocalEndPoints = "${serverIp}:53,127.0.0.1:53";
    forwarders = "1.1.1.1,9.9.9.9";
    forwarderProtocol = "Udp";
    logQueries = true;
    # Loopback for the converge, the LAN address for the UI.
    webServiceLocalAddresses = "127.0.0.1,${serverIp}";
    enableBlocking = true;
    blockingType = "AnyAddress";
    blockListUrls = builtins.concatStringsSep "," blocklists;
    blockListUpdateIntervalHours = 24;
  };

  dhcpScope = {
    name = "lan";
    startingAddress = constants.lanDhcpStart;
    endingAddress = constants.lanDhcpEnd;
    subnetMask = constants.lanNetmask;
    # The API rejects hours outside 0-23.
    leaseTimeDays = 1;
    leaseTimeHours = 0;
    routerAddress = constants.lanGateway;
  };

  reservedLeases = [
    {
      hardwareAddress = "18:31:bf:b7:fd:3f";
      ipAddress = serverIp;
      hostName = "sorbet";
    }
    {
      hardwareAddress = "74:56:3c:30:fc:b7";
      ipAddress = "192.168.0.5";
      hostName = "tiramisu";
    }
    # localtuya stores this address; a new lease breaks the lamp.
    {
      hardwareAddress = "3c:71:bf:26:2d:27";
      ipAddress = "192.168.0.10";
      hostName = "smart-bulb";
    }
  ];
in {
  imports = [
    (import ../../apps/technitium-converge/_module.nix {
      inherit
        apiUrl
        dhcpScope
        reservedLeases
        serverIp
        extHosts
        settings
        zone
        ;
      # Only used when the env file carries the client secret.
      sso = {
        authority = "https://${constants.idDomain}";
        clientId = "technitium";
        scopes = "openid|profile|email|groups";
        groupMap = "admin|Administrators";
      };
    })
  ];

  # The UI listens on the LAN address; DNS and DHCP must pass the host firewall.
  networking.firewall = {
    allowedTCPPorts = [53 5380];
    allowedUDPPorts = [53 67 68];
  };

  systemd.tmpfiles.rules = ["d /var/lib/technitium-dns-server 0755 root root - -"];

  sops.secrets."technitium.env" = {
    sopsFile = ../../secrets/sorbet/technitium.env;
    format = "dotenv";
    key = "";
    owner = "root";
  };

  services.technitium-dns-server.enable = true;

  # DHCP must not start before the LAN interface has its address.
  systemd.services.technitium-dns-server = {
    after = ["network-online.target"];
    wants = ["network-online.target"];
    # A switch that restarts DNS kills image pulls in the same transaction.
    restartIfChanged = false;
    # Read only while Technitium creates auth.config on a fresh state dir.
    serviceConfig = {
      EnvironmentFile = config.sops.secrets."technitium.env".path;
      # DynamicUser makes a symlink that conflicts with the /persist bind mount.
      DynamicUser = lib.mkForce false;
      User = lib.mkForce "root";
      Group = lib.mkForce "root";
    };
  };
}
