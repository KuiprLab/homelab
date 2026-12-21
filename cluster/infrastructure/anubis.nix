_: {
  flake.k8sModules.anubis = {
    config,
    kubenix,
    lib,
    ...
  }: let
    anubis = import ../../modules/_anubis.nix;
    zone = config.homelab.zone.ext;

    # One release per ext service: the chart runs Anubis in reverse-proxy mode with
    # a single TARGET, and the Service lives beside the app Ingress.
    apps = {
      beszel-hub = {
        namespace = "monitoring";
        host = "beszel.${zone}";
        port = 8090;
        secret = "anubis-key-monitoring";
      };
      gotify = {
        namespace = "monitoring";
        host = "gotify.${zone}";
        port = 80;
        secret = "anubis-key-monitoring";
      };
      igotify = {
        namespace = "monitoring";
        host = "igotify.${zone}";
        port = 8080;
        secret = "anubis-key-monitoring";
      };
      pocket-id = {
        namespace = "auth";
        host = "id.${zone}";
        port = 1411;
        secret = "anubis-key-auth";
      };
    };
  in {
    kubernetes.resources.onePasswordItems = {
      anubis-key-auth = {
        metadata.namespace = "auth";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/dzuq2sxoe2gwzrpjtj53uk5rie";
      };
      anubis-key-monitoring = {
        metadata.namespace = "monitoring";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/dzuq2sxoe2gwzrpjtj53uk5rie";
      };
    };

    kubernetes.helm.releases =
      lib.mapAttrs' (name: app:
        lib.nameValuePair "anubis-${name}" {
          inherit (app) namespace;
          noHooks = true;
          # The published chart index points at code.brunner.ninja, which Anubis challenges.
          chart =
            (kubenix.lib.helm.fetch {
              chartUrl = "https://brunner.ninja/charts/anubis-1.28.2.tgz";
              chart = "anubis";
              sha256 = "5G3XRbtzH5upUmBNxV9nh9wNKJ0+S2zFylVO/ZRMO98=";
            }).overrideAttrs (old: {
              # The URL fetch leaves an empty anubis-1.28.2.tgz/ beside the chart.
              buildCommand = builtins.replaceStrings ["cp -r chart/*/ $out"] ["cp -r chart/anubis/ $out"] old.buildCommand;
            });
          values = {
            fullnameOverride = "${name}-anubis";
            target = "http://${name}.${app.namespace}.svc.cluster.local:${toString app.port}";
            publicUrl = "";
            redirectDomains = app.host;
            cookieDomain = "";
            cookieExpirationTime = "1h";
            signingSecret = {
              name = app.secret;
              key = "ED25519_PRIVATE_KEY_HEX";
            };
            policy = {
              create = true;
              content = anubis.policy;
            };
            resources = {
              requests = {
                cpu = "10m";
                memory = "32Mi";
              };
              limits = {
                cpu = "200m";
                memory = "128Mi";
              };
            };
          };
        })
      apps;
  };
}
