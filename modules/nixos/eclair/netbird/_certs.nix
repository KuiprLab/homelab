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
  # statically. The same pair covers netbird.ext for the server's own TLS.
  sops.secrets."netbird-cert-dns" = {
    sopsFile = ../../../../secrets/eclair/traefik.env;
    format = "dotenv";
    key = "BUNNY_API_KEY";
  };

  systemd.services.netbird-certs = {
    description = "Issue the ext wildcard certificate through bunny DNS-01";
    path = [pkgs.lego pkgs.coreutils pkgs.findutils];
    serviceConfig.Type = "oneshot";
    script = ''
      install -d -m 0700 ${legoDir} ${serverCerts}
      install -d -m 0750 -o 1000 -g 1000 ${proxyCerts}
      export BUNNY_API_KEY="$(cat ${config.sops.secrets."netbird-cert-dns".path})"

      lego_args=(--path ${legoDir} --email ${email} --accept-tos --dns bunny
        --domains "*.${domain}" --domains "${domain}")
      if ls ${legoDir}/certificates/*.crt >/dev/null 2>&1; then
        lego "''${lego_args[@]}" renew
      else
        lego "''${lego_args[@]}" run
      fi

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

  systemd.timers.netbird-certs = {
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "daily";
      Persistent = true;
      RandomizedDelaySec = "1h";
    };
  };

  systemd.services."podman-netbird-proxy" = {
    wants = ["netbird-certs.service"];
    after = ["netbird-certs.service"];
  };
}
