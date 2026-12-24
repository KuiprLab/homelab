_: let
  constants = import ../../../flake/_constants.nix;

  stateDir = "/var/lib/netbird-monitor";
in {
  systemd.tmpfiles.settings."10-netbird-monitor" = {
    "${stateDir}".d = {mode = "0700";};
  };

  # The setup key arrives with the tofu apply, and the unit reads it at start.
  systemd.services."podman-netbird-monitor" = {
    requires = ["netbird-tofu.service"];
    after = ["netbird-tofu.service"];
    startLimitIntervalSec = 0;
  };

  virtualisation.oci-containers.containers.netbird-monitor = {
    image = "docker.io/netbirdio/netbird:0.86.0@sha256:7f81a50e7c72d5c5503316cf1515052519defda2a291794f52d3bc2b0bac32d7";
    volumes = ["${stateDir}:/etc/netbird"];
    environmentFiles = ["${stateDir}/env"];
    environment = {
      # Userspace mode leaves the host routing table alone; gatus dials the SOCKS
      # listener instead of a tunnel interface.
      NB_USE_NETSTACK_MODE = "true";
      NB_MANAGEMENT_URL = "https://netbird.${constants.extDomain}";
      # Only the podman bridge reaches this, and the listener has no authentication.
      NB_SOCKS5_LISTENER_ADDRESS = "0.0.0.0";
      NB_SOCKS5_LISTENER_PORT = "1080";
    };
    extraOptions = ["--memory=128m"];
    log-driver = "journald";
  };
}
