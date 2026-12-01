_: {
  # Flux kinds have no kubenix schema, so they enter the render as raw objects. The
  # path names the env, so no cluster reconciles the other env's tree.
  flake.k8sModules.flux = {config, ...}: {
    kubernetes.objects = [
      {
        apiVersion = "source.toolkit.fluxcd.io/v1";
        kind = "GitRepository";
        metadata = {
          name = "flux-system";
          namespace = "flux-system";
        };
        spec = {
          interval = "1m";
          url = "https://github.com/KuiprLab/homelab";
          ref.branch = "rendered";
        };
      }
      {
        apiVersion = "kustomize.toolkit.fluxcd.io/v1";
        kind = "Kustomization";
        metadata = {
          name = "flux-system";
          namespace = "flux-system";
        };
        spec = {
          interval = "10m";
          path = "./${config.homelab.env}";
          prune = true;
          wait = false;
          timeout = "20m";
          retryInterval = "2m";
          # Home Assistant allows a 15-minute startup, so the check cannot fail faster.
          healthChecks = config.homelab.healthChecks;
          sourceRef = {
            kind = "GitRepository";
            name = "flux-system";
          };
        };
      }
    ];
  };
}
