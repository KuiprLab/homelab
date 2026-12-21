{config, ...}: let
  constants = config.flake.constants;
in {
  # Technitium runs on the node, not in the cluster, so the Service has no
  # selector and the Endpoints point at the node address by hand.
  flake.k8sModules.technitium = {config, ...}: let
    host = "technitium.${config.homelab.zone.int}";
    ingress = import ../../modules/_ingress.nix;
  in {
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
            # Traefik matches endpoint ports by name, so it must match the Service port.
            ports = [
              {
                name = "http";
                port = 5380;
              }
            ];
          }
        ];
      };

      pocketIDOIDCClients.technitium = {
        metadata.namespace = "traefik";
        spec = {
          name = "Technitium DNS";
          # Technitium always redirects to /sso/callback.
          callbackUrls = ["https://${host}/sso/callback"];
        };
      };

      ingresses.technitium = ingress {
        inherit host;
        namespace = "traefik";
        service = "technitium";
        port = 5380;
      };
    };
  };
}
