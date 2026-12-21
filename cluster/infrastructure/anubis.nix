_: {
  flake.k8sModules.anubis = {
    config,
    kubenix,
    lib,
    ...
  }: let
    anubis = import ../../modules/_anubis.nix;
    ext = import ../../modules/_extServices.nix;
    inherit (ext) services;
    zone = config.homelab.zone.ext;
    namespaces = lib.unique (lib.mapAttrsToList (_: service: service.namespace) services);

    chart =
      (kubenix.lib.helm.fetch {
        chartUrl = "https://brunner.ninja/charts/anubis-1.28.2.tgz";
        chart = "anubis";
        sha256 = "5G3XRbtzH5upUmBNxV9nh9wNKJ0+S2zFylVO/ZRMO98=";
      }).overrideAttrs (old: {
        # The URL fetch leaves an empty anubis-1.28.2.tgz/ beside the chart.
        buildCommand = builtins.replaceStrings ["cp -r chart/*/ $out"] ["cp -r chart/anubis/ $out"] old.buildCommand;
      });
  in {
    kubernetes.resources = {
      onePasswordItems = lib.listToAttrs (map (namespace:
          lib.nameValuePair "anubis-key-${namespace}" {
            metadata.namespace = namespace;
            spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/dzuq2sxoe2gwzrpjtj53uk5rie";
          })
        namespaces);

      # Every public ext entry gets an Ingress that ends at its Anubis Service.
      ingresses = lib.listToAttrs (map (name: let
          service = services.${name};
          host = "${name}.${zone}";
        in
          lib.nameValuePair service.resource {
            metadata.namespace = service.namespace;
            spec = {
              ingressClassName = "traefik";
              tls = [{hosts = [host];}];
              rules = [
                {
                  inherit host;
                  http.paths = [
                    {
                      path = "/";
                      pathType = "Prefix";
                      backend.service = {
                        name = "${service.resource}-anubis";
                        port.number = ext.anubisPort;
                      };
                    }
                  ];
                }
              ];
            };
          })
        (lib.attrNames services));
    };

    kubernetes.helm.releases =
      lib.mapAttrs' (name: service:
        lib.nameValuePair "anubis-${service.resource}" {
          inherit (service) namespace;
          noHooks = true;
          # The published chart index points at code.brunner.ninja, which Anubis challenges.
          inherit chart;
          values = {
            fullnameOverride = "${service.resource}-anubis";
            target = "http://${service.resource}.${service.namespace}.svc.cluster.local:${toString service.port}";
            publicUrl = "";
            redirectDomains = "${name}.${zone}";
            # One Anubis pass covers every ext service, including Pocket ID during OIDC login.
            cookieDomain = zone;
            cookieExpirationTime = "1h";
            signingSecret = {
              name = "anubis-key-${service.namespace}";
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
      services;
  };
}
