_: {
  flake.k8sModules.netbird-operator = {
    config,
    kubenix,
    ...
  }: {
    kubernetes.resources = {
      namespaces.netbird = {};

      onePasswordItems."netbird-mgmt-api-key" = {
        metadata.namespace = "netbird";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/jeq5sj35lvsyvug7csqktebajq";
      };

      networkRouters.sorbet = {
        metadata.namespace = "netbird";
        # The zone must exist in the NetBird dashboard before this reconciles.
        spec.dnsZoneRef.name = "k8s.${config.homelab.zone.int}";
      };

      # serviceRef carries no namespace, so the resource sits next to the service.
      networkResources.int-edge = {
        metadata.namespace = "traefik";
        spec = {
          networkRouterRef = {
            name = "sorbet";
            namespace = "netbird";
          };
          serviceRef.name = "traefik";
          groups = [{name = "All";}];
        };
      };
    };

    kubernetes.helm.releases.netbird-operator = {
      namespace = "netbird";
      noHooks = true;
      # The NetworkRouter below needs the CRD in the render.
      includeCRDs = true;
      chart = kubenix.lib.helm.fetch {
        chartUrl = "oci://ghcr.io/netbirdio/helm-charts/netbird-operator";
        chart = "netbird-operator";
        version = "0.9.0";
        sha256 = "gn7ixSrmFExR+FJOKJCuRcgd80kWneal8Sju/i8MHJc=";
      };
      values = {
        # The chart defaults to the NetBird cloud API. Without this the operator
        # never reaches our own management server.
        managementURL = "https://netbird.${config.homelab.zone.ext}";
        cluster.name = "sorbet";

        # No cert-manager in the cluster, so Helm generates the webhook pair itself.
        # That pair changes on every render, hence the policy below.
        webhook.enableCertManager = false;
        # A stale cert must never block pod creation on a one-node cluster.
        webhook.failurePolicy = "Ignore";

        operator.resources = {
          requests = {
            cpu = "10m";
            memory = "64Mi";
          };
          limits = {
            cpu = "200m";
            memory = "256Mi";
          };
        };
        operator.tolerations = [
          {
            key = "node-role.kubernetes.io/control-plane";
            operator = "Exists";
            effect = "NoSchedule";
          }
        ];
      };
    };
  };
}
