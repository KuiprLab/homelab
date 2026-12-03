{
  flake.k8sModules.pangolin = {kubenix, ...}: {
    kubernetes.resources = {
      namespaces.pangolin = {};

      onePasswordItems.pangolin-site-sorbet = {
        metadata.namespace = "pangolin";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/hu5cjy6vs2sl7pg7dml6xq3n4m";
      };
    };

    # The site connector dials out to Pangolin, so it needs no Service and no ingress.
    kubernetes.helm.releases.pangolin-cli = {
      namespace = "pangolin";
      noHooks = true;
      chart = kubenix.lib.helm.fetch {
        repo = "https://charts.fossorial.io";
        chart = "pangolin-cli";
        version = "0.1.1";
        sha256 = "ny6mxArSO0XNHSjJALqPKRnhRUiBm3AKjYzJxUexbMc=";
      };
      values.siteInstances = [
        {
          name = "sorbet";
          enabled = true;
          replicas = 1;
          auth.existingSecretName = "pangolin-site-sorbet";
          service.enabled = false;
          resources = {
            requests = {
              cpu = "10m";
              memory = "64Mi";
            };
            limits = {
              cpu = "200m";
              memory = "128Mi";
            };
          };
        }
      ];
    };
  };
}
