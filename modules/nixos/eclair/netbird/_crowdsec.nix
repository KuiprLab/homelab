{
  config,
  pkgs,
  ...
}: let
  stateDir = "/var/lib/netbird-crowdsec";
  envFile = "${stateDir}/env";

  # Mounted over the image's acquis.d, so the rest of /etc/crowdsec stays intact.
  acquis = (pkgs.formats.yaml {}).generate "crowdsec-appsec.yaml" {
    source = "appsec";
    listen_addr = "0.0.0.0:7422";
    labels.type = "appsec";
    appsec_configs = ["crowdsecurity/appsec-default"];
  };

  # The image registers a bouncer per BOUNCER_KEY_* variable; the proxy uses its own.
  renderEnv = pkgs.writeShellScript "crowdsec-env" ''
    set -eu
    umask 077
    install -d -m 0700 ${stateDir}/data ${stateDir}/etc
    key=$(tr -d '\n' < ${config.sops.secrets."crowdsec/lapi-key".path})
    proxyKey=$(tr -d '\n' < ${config.sops.secrets."crowdsec/proxy-key".path})
    printf 'BOUNCER_KEY_netbird_dashboard=%s\nBOUNCER_KEY_netbird_proxy=%s\n' \
      "$key" "$proxyKey" > ${envFile}
  '';
in {
  sops.secrets."crowdsec/lapi-key" = {
    sopsFile = ../../../../secrets/eclair/crowdsec.env;
    format = "dotenv";
    key = "CROWDSEC_LAPI_KEY";
  };

  sops.secrets."crowdsec/proxy-key" = {
    sopsFile = ../../../../secrets/eclair/crowdsec-proxy.env;
    format = "dotenv";
    key = "CROWDSEC_PROXY_KEY";
  };

  systemd.tmpfiles.settings."10-netbird-crowdsec" = {
    "${stateDir}".d = {mode = "0700";};
    "${stateDir}/data".d = {mode = "0700";};
    "${stateDir}/etc".d = {mode = "0700";};
  };

  systemd.services."podman-netbird-crowdsec".serviceConfig = {
    CPUWeight = 400;
    IOWeight = 400;
    ExecStartPre = renderEnv;
  };

  virtualisation.oci-containers.containers.netbird-crowdsec = {
    image = "docker.io/crowdsecurity/crowdsec:v1.8.1@sha256:0f2523fa61ef507f15d953045cface490cc880670c62f2755ced17524107f71a";
    environment.COLLECTIONS = "crowdsecurity/linux crowdsecurity/appsec-virtual-patching crowdsecurity/appsec-generic-rules";
    environmentFiles = [envFile];
    volumes = [
      "${stateDir}/etc:/etc/crowdsec"
      "${stateDir}/data:/var/lib/crowdsec/data"
      "${acquis}:/etc/crowdsec/acquis.d/appsec.yaml:ro"
    ];
    # Traefik must not start before the LAPI answers; the unit reports ready on health.
    podman.sdnotify = "healthy";
    extraOptions = [
      "--health-cmd=cscli lapi status >/dev/null 2>&1 && bash -c '</dev/tcp/127.0.0.1/7422'"
      "--health-interval=10s"
      "--health-timeout=5s"
      "--health-retries=15"
      "--health-start-period=30s"
      "--memory=384m"
    ];
    log-driver = "journald";
  };
}
