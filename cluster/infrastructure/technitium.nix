{config, ...}: let
  constants = config.flake.constants;
in {
  # Technitium runs on the node, not in the cluster, so the Service has no
  # selector and the Endpoints point at the node address by hand.
  flake.k8sModules.technitium = _: {
    kubernetes.resources = {
      services.technitium = {
        metadata.namespace = "traefik";
        spec = {
          ports.http = {
            port = 5380;
            targetPort = 5380;
          };
        };
      };

      endpoints.technitium = {
        metadata = {
          name = "technitium";
          namespace = "traefik";
        };
        subsets = [
          {
            addresses = [{ip = constants.lanIp;}];
            ports = [{port = 5380;}];
          }
        ];
      };

      pocketIDOIDCClients.technitium = {
        metadata.namespace = "traefik";
        spec = {
          name = "Technitium DNS";
          # Technitium always redirects to /sso/callback.
          callbackUrls = ["https://technitium.int.${constants.baseDomain}/sso/callback"];
        };
      };

      ingresses.technitium = {
        metadata.namespace = "traefik";
        spec = {
          ingressClassName = "traefik";
          tls = [{hosts = ["technitium.int.${constants.baseDomain}"];}];
          rules = [
            {
              host = "technitium.int.${constants.baseDomain}";
              http.paths = [
                {
                  path = "/";
                  pathType = "Prefix";
                  backend.service = {
                    name = "technitium";
                    port.number = 5380;
                  };
                }
              ];
            }
          ];
        };
      };
    };
  };
}
