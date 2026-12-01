_: let
  beszel = import ../../../modules/_beszel.nix;
in {
  flake.k8sModules.beszel-hub = {config, ...}: let
    host =
      if config.homelab.env == "prod"
      then beszel.host
      else "beszel.${config.homelab.zone.ext}";
  in {
    kubernetes.resources = {
      persistentVolumeClaims.beszel-hub-data = {
        metadata.namespace = "monitoring";
        metadata.annotations."k8up.io/backup" = "true";
        spec = {
          accessModes = ["ReadWriteOnce"];
          storageClassName = "local-path";
          resources.requests.storage = "2Gi";
        };
      };

      onePasswordItems.beszel-hub = {
        metadata.namespace = "monitoring";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/ewrsllnfcrw4bhjknf5yegsfpi";
      };

      # Deployment and Service belong to the beszel-hub chart; see beszel-charts.nix.

      pocketIDOIDCClients.beszel = {
        metadata.namespace = "monitoring";
        spec = {
          name = "Beszel";
          description = "Host monitoring";
          callbackUrls = ["https://${host}/api/oauth2-redirect"];
        };
      };

      ingresses.beszel-hub = {
        metadata.namespace = "monitoring";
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
                    name = "beszel-hub";
                    port.number = 8090;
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
