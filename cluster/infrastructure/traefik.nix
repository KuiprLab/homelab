_: {
  flake.k8sModules.traefik = _: {
    kubernetes.resources = {
      persistentVolumeClaims.traefik-acme = {
        metadata.namespace = "traefik";
        spec = {
          accessModes = ["ReadWriteOnce"];
          storageClassName = "local-path";
          resources.requests.storage = "1Gi";
        };
      };

      onePasswordItems.traefik-acme = {
        metadata.namespace = "traefik";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/q34earjholgto7umyqvwmxh3ze";
      };

      # Deployment, Service, IngressClass and RBAC belong to the traefik chart.
      # See traefik-chart.nix.
    };
  };
}
