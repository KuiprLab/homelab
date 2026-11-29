_: {
  # Upstream charts, published to GHCR by the Beszel author. The hub chart owns the
  # Deployment and the Service; the PVC, Ingress and Pocket ID client stay in
  # beszel-hub.nix, and the agent stays Nix because the chart cannot set dnsPolicy,
  # which a hostNetwork pod needs to reach the hub by service name.
  flake.k8sDocs.beszel-charts = [
    {
      apiVersion = "source.toolkit.fluxcd.io/v1";
      kind = "OCIRepository";
      metadata = {
        name = "beszel-hub";
        namespace = "flux-system";
      };
      spec = {
        interval = "24h";
        url = "oci://ghcr.io/henrygd/beszel-charts/beszel-hub";
        ref.tag = "0.1.4";
      };
    }
    {
      apiVersion = "helm.toolkit.fluxcd.io/v2";
      kind = "HelmRelease";
      metadata = {
        name = "beszel-hub";
        namespace = "monitoring";
      };
      spec = {
        interval = "10m";
        chartRef = {
          kind = "OCIRepository";
          name = "beszel-hub";
          namespace = "flux-system";
        };
        values = {
          fullnameOverride = "beszel-hub";
          image.tag = "0.21.2";
          env = {
            DATA_DIR = "/beszel_data";
            DISABLE_SSH = "true";
            USER_CREATION = "true";
            DISABLE_PASSWORD_AUTH = "true";
          };
          persistentVolumeClaim = {
            enabled = true;
            existingClaim = "beszel-hub-data";
          };
          service.port = 8090;
          ingress.enabled = false;
          podSecurityContext = {
            runAsNonRoot = true;
            runAsUser = 65532;
            runAsGroup = 65532;
            fsGroup = 65532;
            seccompProfile.type = "RuntimeDefault";
          };
          securityContext = {
            allowPrivilegeEscalation = false;
            capabilities.drop = ["ALL"];
          };
          resources = {
            requests = {
              cpu = "10m";
              memory = "64Mi";
            };
            limits = {
              cpu = "300m";
              memory = "256Mi";
            };
          };
          tolerations = [
            {
              key = "node-role.kubernetes.io/control-plane";
              operator = "Exists";
              effect = "NoSchedule";
            }
          ];
        };
      };
    }
  ];
}
