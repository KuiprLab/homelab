{
  config,
  pkgs,
  ...
}: let
  constants = import ../../../flake/_constants.nix;

  stateDir = "/var/lib/netbird-proxy";
  certDir = "${stateDir}/certs";
  tokenFile = "${stateDir}/token";
  # On disk, not in /run: a generation switch restarts the container and must
  # still find the token.
  envFile = "${stateDir}/env";

  acmeJson = "/var/lib/netbird-traefik/letsencrypt/acme.json";
  wildcard = "*.${constants.extDomain}";

  crowdsecApi = "http://netbird-crowdsec:8080";
  crowdsecKey = "${constants.netbirdCrowdsecKeys}/proxy";

  podman = "${config.virtualisation.podman.package}/bin/podman";

  # The proxy does not speak DNS-01, so it serves the wildcard Traefik obtains.
  certField = field: ''
    ${pkgs.jq}/bin/jq -r --arg d '${wildcard}' \
      '[.letsencrypt.Certificates[]? | select(.domain.main == $d)] | first | .${field} // empty' \
      ${acmeJson} 2>/dev/null || true
  '';
in {
  systemd = {
    tmpfiles.settings."10-netbird-proxy" = {
      "${stateDir}".d = {mode = "0700";};
      # The proxy reads the certificate store as uid 1000.
      "${certDir}".d = {
        mode = "0700";
        user = "1000";
        group = "1000";
      };
    };

    services = {
      # Traefik renews 30 days ahead; the timer copies the renewed pair over.
      netbird-proxy-certs = {
        description = "Copy the Traefik wildcard certificate to the reverse proxy";
        wantedBy = ["multi-user.target"];
        # The certificate arrives a minute after a cold boot, so the unit must retry
        # until it exists instead of giving up on the start limit.
        startLimitIntervalSec = 0;
        requires = ["podman-netbird-traefik.service"];
        after = ["podman-netbird-traefik.service"];
        serviceConfig = {
          Type = "oneshot";
          Restart = "on-failure";
          RestartSec = 60;
        };
        script = ''
          set -eu
          umask 077
          cert=$(${certField "certificate"})
          key=$(${certField "key"})
          [ -n "$cert" ] && [ -n "$key" ] || {
            echo "no ${wildcard} certificate in ${acmeJson}" >&2
            exit 1
          }
          tmp=$(mktemp -d)
          trap 'rm -rf "$tmp"' EXIT
          printf '%s' "$cert" | base64 -d > "$tmp/tls.crt"
          printf '%s' "$key" | base64 -d > "$tmp/tls.key"
          # Rename over the old pair, so a reader never sees half a certificate.
          install -o 1000 -g 1000 -m 0644 "$tmp/tls.crt" ${certDir}/.tls.crt
          install -o 1000 -g 1000 -m 0600 "$tmp/tls.key" ${certDir}/.tls.key
          mv -f ${certDir}/.tls.crt ${certDir}/tls.crt
          mv -f ${certDir}/.tls.key ${certDir}/tls.key
        '';
      };

      # The token is a row in the management store, so a rebuilt host must mint a new
      # one. It stays on the host and never enters git.
      netbird-proxy-env = {
        description = "Render the reverse proxy environment";
        requires = ["podman-netbird-server.service" "netbird-crowdsec-env.service"];
        after = ["podman-netbird-server.service" "netbird-crowdsec-env.service"];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          # The upstream image runs as uid 1000 and reads the certificate store.
          chown -R 1000:1000 ${certDir}

          if [ ! -s ${tokenFile} ]; then
            umask 077
            token=""
            for _ in $(seq 1 12); do
              token=$(${podman} exec netbird-server \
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
          [ -s ${crowdsecKey} ] || { echo "no CrowdSec bouncer key" >&2; exit 1; }
          printf 'NB_PROXY_CROWDSEC_API_URL=%s\n' ${crowdsecApi} >> ${envFile}
          printf 'NB_PROXY_CROWDSEC_API_KEY=%s\n' "$(cat ${crowdsecKey})" >> ${envFile}
          chmod 0600 ${envFile}
        '';
      };

      # A backend peer restart leaves the embedded client's WireGuard tunnel stuck
      # until the proxy process restarts.
      netbird-proxy-health = {
        description = "Restart the reverse proxy when its embedded client is unhealthy";
        after = ["podman-netbird-proxy.service"];
        serviceConfig.Type = "oneshot";
        script = ''
          set -eu
          health=$(${podman} exec netbird-proxy /busybox/wget -qO- --timeout=5 \
            http://127.0.0.1:8080/healthz 2>/dev/null || true)
          if [ -n "$health" ] && printf '%s' "$health" | ${pkgs.jq}/bin/jq -e '
            .status == "ok"
            and .checks.all_clients_healthy == true
            and (.clients | length > 0)
            and all(.clients[];
              .healthy == true
              and .management_connected == true
              and .signal_connected == true
              and .peers_connected >= .peers_total
            )
          ' >/dev/null 2>&1; then
            exit 0
          fi
          echo "netbird-proxy unhealthy: $health" >&2
          systemctl --no-block restart podman-netbird-proxy.service
        '';
      };

      "podman-netbird-proxy" = {
        requires = ["netbird-proxy-env.service"];
        # A failed cert run must not take the proxy unit down with it.
        after = ["netbird-proxy-env.service" "netbird-proxy-certs.service"];
        startLimitIntervalSec = 0;
      };
    };

    timers = {
      netbird-proxy-certs = {
        wantedBy = ["timers.target"];
        timerConfig = {
          OnBootSec = "5min";
          OnUnitActiveSec = "1h";
        };
      };

      netbird-proxy-health = {
        wantedBy = ["timers.target"];
        timerConfig = {
          OnBootSec = "5min";
          OnUnitActiveSec = "5min";
        };
      };
    };
  };

  networking.firewall.allowedUDPPorts = [51820];

  virtualisation.oci-containers.containers.netbird-proxy = {
    image = "docker.io/netbirdio/reverse-proxy:0.86.1@sha256:210627f1a9e2d0cfc79e724a4f017de3f70d1244efd24fb3f0abae2d294e09f5";
    volumes = ["${certDir}:/certs"];
    ports = ["51820:51820/udp"];
    environment = {
      # Every ext name is a service subdomain, so no custom domain and no CNAME.
      NB_PROXY_DOMAIN = constants.extDomain;
      # Same podman network as netbird-server, so the token never crosses a proxy.
      NB_PROXY_MANAGEMENT_ADDRESS = "http://netbird-server:80";
      NB_PROXY_ALLOW_INSECURE = "true";
      NB_PROXY_ADDRESS = ":8443";
      # Traefik passes the TLS connection through, and the wildcard covers every
      # service name.
      NB_PROXY_CERTIFICATE_DIRECTORY = "/certs";
      NB_PROXY_FORWARDED_PROTO = "https";
      NB_PROXY_PROXY_PROTOCOL = "true";
      # Traefik keeps a fixed address on the bridge, so only it can prepend the header.
      NB_PROXY_TRUSTED_PROXIES = constants.proxyEdgeIp;
    };
    environmentFiles = [envFile];
    dependsOn = ["netbird-server"];
    extraOptions = [
      # The embedded client dials Signal and the relay at the public name, and
      # eclair has no hairpin NAT. Traefik holds a fixed address on the bridge.
      "--add-host=netbird.${constants.extDomain}:${constants.proxyEdgeIp}"
      "--ip=10.88.0.7"
      "--memory=256m"
    ];
    log-driver = "journald";
  };
}
