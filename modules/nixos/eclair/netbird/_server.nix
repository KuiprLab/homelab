{
  lib,
  pkgs,
  ...
}: let
  constants = import ../../../flake/_constants.nix;

  domain = "netbird.${constants.extDomain}";
  stateDir = "/var/lib/netbird";
  configFile = "${stateDir}/config.yaml";

  # One vCPU: a comin build must not starve the public edge.
  edgePriority = {
    CPUWeight = 800;
    IOWeight = 800;
  };

  # The store is world-readable, so the three keys are generated at first start
  # and never leave the host.
  renderConfig = pkgs.writeShellScript "netbird-config" ''
    set -eu
    umask 077
    install -d -m 0750 ${stateDir}
    if [ -s ${configFile} ]; then
      exit 0
    fi
    key() { ${lib.getExe' pkgs.openssl "openssl"} rand -base64 32; }
    cat > ${configFile} <<EOF
    server:
      listenAddress: ":80"
      exposedAddress: "https://${domain}:443"
      stunPorts:
        - 3478
      metricsPort: 9090
      healthcheckAddress: ":9000"
      logLevel: "info"
      logFile: "console"

      authSecret: "$(key)"
      dataDir: "${stateDir}"

      auth:
        issuer: "https://${domain}/oauth2"
        signKeyRefreshEnabled: true
        sessionCookieEncryptionKey: "$(key)"
        dashboardRedirectURIs:
          - "https://${domain}/nb-auth"
          - "https://${domain}/nb-silent-auth"
        cliRedirectURIs:
          - "http://localhost:53000/"

      reverseProxy:
        trustedHTTPProxies:
          - "10.88.0.0/16"

      store:
        engine: "sqlite"
        encryptionKey: "$(key)"
    EOF
  '';
in {
  networking.firewall.allowedUDPPorts = [3478];

  systemd.services."podman-netbird-server".serviceConfig = {
    inherit (edgePriority) CPUWeight IOWeight;
    ExecStartPre = renderConfig;
  };

  virtualisation.oci-containers.containers.netbird-server = {
    image = "docker.io/netbirdio/netbird-server:0.86.1@sha256:f120af4a588bd4e7eb7531af9a92c510b8e98f18eda168bbf3d01e2818186479";
    volumes = ["${stateDir}:${stateDir}"];
    ports = ["3478:3478/udp"];
    cmd = ["--config" configFile];
    environment = {
      NB_MCP_ENABLED = "true";
    };
    extraOptions = ["--ip=10.88.0.3" "--memory=448m"];
    log-driver = "journald";
  };
}
