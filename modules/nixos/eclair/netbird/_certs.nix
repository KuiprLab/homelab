{
  config,
  pkgs,
  ...
}: let
  constants = import ../../../flake/_constants.nix;

  domain = constants.extDomain;
  legoDir = "/var/lib/lego";
  proxyCerts = "/var/lib/netbird-proxy/certs/wildcard";
  serverCerts = "/var/lib/netbird/tls";
  email = "62436912+frostplexx@users.noreply.github.com";
in {
  # The proxy cannot do DNS-01 itself, so one wildcard is issued here and served
  # statically. The same pair covers netbird.ext for the server's own TLS. The key
  # arrives as a dotenv line, so the value is stripped from it.
  sops.secrets."netbird-cert-dns" = {
    sopsFile = ../../../../secrets/eclair/traefik.env;
    format = "dotenv";
  };

  systemd = {
    timers.netbird-certs = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnCalendar = "daily";
        Persistent = true;
        RandomizedDelaySec = "1h";
      };
    };

    servivers = {
      netbird-certs = {
        description = "Issue the ext wildcard certificate through bunny DNS-01";
        path = [pkgs.lego pkgs.coreutils pkgs.findutils];
        unitConfig.StartLimitIntervalSec = 3600;
        # Each failed attempt burns a Let's Encrypt authorization for the domain.
        serviceConfig.StartLimitBurst = 3;
        serviceConfig.Type = "oneshot";
        script = ''
          install -d -m 0700 ${legoDir} ${serverCerts}
          install -d -m 0750 -o 1000 -g 1000 ${proxyCerts}
          export BUNNY_API_KEY="$(sed -n 's/^BUNNY_API_KEY=//p' ${config.sops.secrets."netbird-cert-dns".path})"

          # lego v5 takes the storage and DNS flags on the run subcommand, and run
          # renews when the pair is close to expiry.
          lego run --path ${legoDir} --email ${email} --accept-tos --dns bunny \
            --domains "*.${domain}" --domains "${domain}"

          crt=$(ls -t ${legoDir}/certificates/*.crt | head -n 1)
          key="''${crt%.crt}.key"
          before=$(sha256sum ${serverCerts}/tls.crt 2>/dev/null || echo none)

          install -m 0640 -o 1000 -g 1000 "$crt" ${proxyCerts}/tls.crt
          install -m 0600 -o 1000 -g 1000 "$key" ${proxyCerts}/tls.key
          install -m 0644 "$crt" ${serverCerts}/tls.crt
          install -m 0600 "$key" ${serverCerts}/tls.key

          # The proxy reloads its directory; the server reads its pair at start.
          after=$(sha256sum ${serverCerts}/tls.crt)
          if [ "$before" != "$after" ]; then
            systemctl try-restart podman-netbird-server.service
          fi
        '';
      };

      "podman-netbird-proxy" = {
        wants = ["netbird-certs.service"];
        after = ["netbird-certs.service"];
      };
    };
  };
}
