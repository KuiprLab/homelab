# Internal subdomains: LAN DNS, NetBird, gatus and forward auth derive from this list.
{
  services = {
    aurral = {};
    koito.healthPath = "/api/v1/health";
    octo-fiesta = {};
    scrobble.healthPath = "/healthz";
    slskd.gatus = false;
    subtidal = {};
    tidarr = {};
    paperless = {};
    radar = {};
    technitium = {};
    has = {};
    unifi = {};
    crowdsec.gatus = false;
  };

  forwardAuth = ["slskd" "scrobble" "koito"];
}
