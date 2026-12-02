_: {
  # Upstream chart, published by the Beszel author. It owns the Deployment and the
  # Service; the PVC, Ingress and Pocket ID client stay in beszel-hub.nix, and the
  # agent stays Nix because the chart cannot set dnsPolicy, which a hostNetwork pod
  # needs to reach the hub by service name.
  flake.k8sModules.beszel-charts = {kubenix, ...}: {
    kubernetes.helm.releases.beszel-hub = {
      namespace = "monitoring"; # Smoke-test pods are Helm hooks; they must not land in the manifests.
      noHooks = true;
      chart = kubenix.lib.helm.fetch {
        chartUrl = "oci://ghcr.io/henrygd/beszel-charts/beszel-hub";
        chart = "beszel-hub";
        version = "0.1.11";
        sha256 = "kdHDnXXpxxZT1g67XF+94/uBEVntFSHwixIO8/mrNKg=";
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
  };
}
