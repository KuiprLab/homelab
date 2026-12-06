_: {
  # The operator resolves each serviceRef to a ClusterIP, so OpenTofu can target the
  # service directly. Traefik would answer a plain request with its https redirect.
  flake.k8sModules.netbird-services = {config, ...}: {
    kubernetes.resources.networkResources = {
      beszel-hub = {
        metadata.namespace = "monitoring";
        spec = {
          networkRouterRef = {
            name = "sorbet";
            namespace = "netbird";
          };
          serviceRef.name = "beszel-hub";
          groups = [{name = "All";}];
        };
      };

      gotify = {
        metadata.namespace = "monitoring";
        spec = {
          networkRouterRef = {
            name = "sorbet";
            namespace = "netbird";
          };
          serviceRef.name = "gotify";
          groups = [{name = "All";}];
        };
      };

      igotify = {
        metadata.namespace = "monitoring";
        spec = {
          networkRouterRef = {
            name = "sorbet";
            namespace = "netbird";
          };
          serviceRef.name = "igotify";
          groups = [{name = "All";}];
        };
      };

      pocket-id = {
        metadata.namespace = "auth";
        spec = {
          networkRouterRef = {
            name = "sorbet";
            namespace = "netbird";
          };
          serviceRef.name = "pocket-id";
          groups = [{name = "All";}];
        };
      };
    };
  };
}
