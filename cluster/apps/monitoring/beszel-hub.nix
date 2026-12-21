_: {
  flake.k8sModules.beszel-hub = {config, ...}: let
    host = "beszel.${config.homelab.zone.ext}";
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

      # Deployment and Service belong to the beszel-hub chart; see beszel-charts.nix.

      pocketIDOIDCClients.beszel = {
        metadata.namespace = "monitoring";
        spec = {
          name = "Beszel";
          notes = "Host monitoring";
          callbackUrls = ["https://${host}/api/oauth2-redirect"];
        };
      };
    };
  };
}
