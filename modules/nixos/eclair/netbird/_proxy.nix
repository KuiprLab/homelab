{config, ...}: let
  constants = import ../../../flake/_constants.nix;

  stateDir = "/var/lib/netbird-proxy";
  tokenFile = "${stateDir}/token";
  # On disk, not in /run: a generation switch restarts the container and must
  # still find the token.
  envFile = "${stateDir}/env";
in {
  systemd = {
    # The ACME state is the certificate store; a lost directory means new certificates.
    tmpfiles.settings."10-netbird-proxy"."${stateDir}".d = {mode = "0700";};

    # The token is a row in the management store, so a rebuilt host must mint a new
    # one. It stays on the host and never enters git.
    services.netbird-proxy-token = {
      description = "Mint the reverse proxy token";
      requires = ["podman-netbird-server.service"];
      after = ["podman-netbird-server.service"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        # The upstream image runs as uid 1000, and ACME writes here.
        mkdir -p ${stateDir}/certs
        chown -R 1000:1000 ${stateDir}/certs

        if [ ! -s ${tokenFile} ]; then
          umask 077
          token=""
          for _ in $(seq 1 12); do
            token=$(${config.virtualisation.podman.package}/bin/podman exec netbird-server \
              /go/bin/netbird-server --config /var/lib/netbird/config.yaml \
              admin token create --name eclair-proxy 2>/dev/null \
              | sed -n 's/^Token: \(nbx_[A-Za-z0-9]*\)$/\1/p' || true)
            [ -n "$token" ] && break
            sleep 5
          done
          [ -n "$token" ] || { echo "netbird-server returned no proxy token" >&2; exit 1; }
          printf '%s\n' "$token" > ${tokenFile}
        fi
        printf 'NB_PROXY_TOKEN=%s\n' "$(cat ${tokenFile})" > ${envFile}
        chmod 0600 ${envFile}
      '';
    };

    services."podman-netbird-proxy" = {
      requires = ["netbird-proxy-token.service"];
      after = ["netbird-proxy-token.service"];
    };
  };

  # The proxy terminates TLS for every service, so eclair keeps no other front.
  virtualisation.oci-containers.containers.netbird-proxy = {
    image = "ghcr.io/netbirdio/reverse-proxy:0.84.1@sha256:7479216e4e2be04c8b8f03689d72bf913e1e24e5f2416cf89e52dc406fcbafc4";
    volumes = ["${stateDir}/certs:/certs"];
    environment = {
      # Every ext name is a service subdomain, so no custom domain and no CNAME.
      NB_PROXY_DOMAIN = constants.extDomain;
      # Same podman network as netbird-server, so the token never crosses a proxy.
      NB_PROXY_MANAGEMENT_ADDRESS = "http://netbird-server:80";
      NB_PROXY_ALLOW_INSECURE = "true";
      NB_PROXY_ADDRESS = ":8443";
      # The wildcard comes from _certs.nix; DNS-01 is not available in the proxy.
      NB_PROXY_ACME_CERTIFICATES = "false";
      NB_PROXY_WILDCARD_CERT_DIR = "/certs/wildcard";
      NB_PROXY_CERTIFICATE_DIRECTORY = "/certs";
      NB_PROXY_FORWARDED_PROTO = "https";
      NB_PROXY_PROXY_PROTOCOL = "true";
      NB_PROXY_TRUSTED_PROXIES = "10.88.0.0/16";
    };
    extraOptions = [
      "--env-file=${envFile}"
      # The embedded client dials Signal and the relay at the public name, and
      # eclair has no hairpin NAT. Traefik holds a fixed address on the bridge.
      "--add-host=netbird.${constants.extDomain}:10.88.0.2"
      "--memory=256m"
    ];
    log-driver = "journald";
  };
}
