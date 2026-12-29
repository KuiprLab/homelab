{
  config,
  lib,
  pkgs,
  ...
}: let
  constants = import ../../../flake/_constants.nix;

  stateDir = "/var/lib/netbird-crowdsec";
  keysDir = constants.netbirdCrowdsecKeys;
  proxyKey = "${keysDir}/proxy";
  dashboardKey = "${keysDir}/dashboard";
  envFile = "${stateDir}/env";
  uiEnvFile = "${stateDir}/web-ui.env";
  uiPasswordFile = "${keysDir}/web-ui";

  openssl = lib.getExe' pkgs.openssl "openssl";
  podman = "${config.virtualisation.podman.package}/bin/podman";

  # The stock image reads acquisition_dir, so this file decides the AppSec listener
  # without touching /etc/crowdsec/config.yaml.
  appsecAcquisition = pkgs.writeText "crowdsec-appsec.yaml" ''
    appsec_configs:
      - crowdsecurity/appsec-default
    labels:
      type: appsec
    listen_addr: 0.0.0.0:7422
    source: appsec
  '';
in {
  # The keys stay on the host: one for the reverse proxy, one for the dashboard
  # middleware. Both reach the LAPI on the podman bridge.
  systemd = {
    tmpfiles.settings."10-netbird-crowdsec" = {
      "${stateDir}".d = {mode = "0700";};
      "${keysDir}".d = {mode = "0700";};
      "${stateDir}/data".d = {mode = "0700";};
      # The web UI image runs as the node user.
      "${stateDir}/web-ui".d = {
        mode = "0700";
        user = "1000";
        group = "1000";
      };
    };

    services = {
      netbird-crowdsec-env = {
        description = "Render the CrowdSec bouncer keys";
        wantedBy = ["multi-user.target"];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          set -eu
          umask 077
          key() {
            if [ ! -s "$1" ]; then
              ${openssl} rand -hex 32 > "$1"
            fi
            cat "$1"
          }
          {
            printf 'BOUNCER_KEY_netbird_proxy=%s\n' "$(key ${proxyKey})"
            printf 'BOUNCER_KEY_netbird_dashboard=%s\n' "$(key ${dashboardKey})"
          } > ${envFile}
          chmod 0600 ${envFile}
        '';
      };

      netbird-crowdsec-web-ui-init = {
        description = "Register the CrowdSec web UI as a LAPI machine";
        wantedBy = ["multi-user.target"];
        requires = ["podman-netbird-crowdsec.service"];
        after = ["podman-netbird-crowdsec.service"];
        startLimitIntervalSec = 0;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          Restart = "on-failure";
          RestartSec = 15;
        };
        script = ''
          set -eu
          umask 077
          password=""
          if [ -s ${uiPasswordFile} ]; then
            password="$(cat ${uiPasswordFile})"
          fi
          if [ -z "$password" ]; then
            password="$(${openssl} rand -hex 32)"
            printf '%s' "$password" > ${uiPasswordFile}
          fi
          for _ in $(seq 1 30); do
            if ${podman} exec netbird-crowdsec cscli lapi status >/dev/null 2>&1; then
              break
            fi
            sleep 2
          done
          ${podman} exec netbird-crowdsec cscli machines add crowdsec-web-ui \
            --password "$password" --force -f /dev/null
          printf 'CONFIG_INSTANCE_LAPI_AUTH_PASSWORD=%s\n' "$password" > ${uiEnvFile}
          chmod 0600 ${uiEnvFile}
        '';
      };

      "podman-netbird-crowdsec" = {
        requires = ["netbird-crowdsec-env.service"];
        after = ["netbird-crowdsec-env.service"];
      };

      "podman-netbird-crowdsec-web-ui" = {
        requires = ["netbird-crowdsec-web-ui-init.service"];
        after = ["netbird-crowdsec-web-ui-init.service"];
      };
    };
  };

  virtualisation.oci-containers.containers = {
    netbird-crowdsec = {
      image = "docker.io/crowdsecurity/crowdsec:v1.8.3@sha256:37c8e8120838a18e1e27e1cd175764018143121972f3934ae801129fcc3c3c42";
      environment = {
        COLLECTIONS = "crowdsecurity/linux crowdsecurity/appsec-virtual-patching crowdsecurity/appsec-generic-rules";
      };
      environmentFiles = [envFile];
      volumes = [
        "${stateDir}/data:/var/lib/crowdsec/data"
        "${appsecAcquisition}:/etc/crowdsec/acquis.d/appsec.yaml:ro"
      ];
      extraOptions = ["--ip=10.88.0.4" "--memory=192m"];
      log-driver = "journald";
    };

    # The LAPI carries the machine password; the web UI only needs the bridge.
    netbird-crowdsec-web-ui = {
      image = "ghcr.io/theduffman85/crowdsec-web-ui:2026.12.15@sha256:eaf2e8e0caaebd55b9ae201d9b2a8e3cb6a44d05361021bb8ac772932ff3e164";
      ports = ["127.0.0.1:3000:3000"];
      volumes = ["${stateDir}/web-ui:/app/data"];
      environment = {
        CONFIG_INSTANCE_NAME = "eclair";
        CONFIG_INSTANCE_LAPI_URL = "http://netbird-crowdsec:8080";
        CONFIG_INSTANCE_LAPI_AUTH_USERNAME = "crowdsec-web-ui";
        CONFIG_INSTANCE_METRICS_URL = "http://netbird-crowdsec:6060/metrics";
        CONFIG_UI_TIME_ZONE = "Europe/Berlin";
      };
      environmentFiles = [uiEnvFile];
      dependsOn = ["netbird-crowdsec"];
      extraOptions = ["--ip=10.88.0.11" "--memory=256m"];
      log-driver = "journald";
    };
  };
}
