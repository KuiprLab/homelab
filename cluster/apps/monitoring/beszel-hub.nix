_: {
  flake.k8sModules.beszel-hub = _: {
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
          callbackUrls = ["https://beszel.dev.kuipr.de/api/oauth2-redirect"];
        };
      };

      ingresses.beszel-hub = {
        metadata.namespace = "monitoring";
        spec = {
          ingressClassName = "traefik";
          tls = [{hosts = ["beszel.dev.kuipr.de"];}];
          rules = [
            {
              host = "beszel.dev.kuipr.de";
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
