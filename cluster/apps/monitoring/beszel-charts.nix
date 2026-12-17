_: {
  # Upstream chart, published by the Beszel author. It owns the Deployment and the
  # Service; the PVC, Ingress and Pocket ID client stay in beszel-hub.nix, and the
  # agent stays Nix because the chart cannot set dnsPolicy, which a hostNetwork pod
  # needs to reach the hub by service name. The chart template renders no env block,
  # so no value here can set one.
  flake.k8sModules.beszel-charts = {kubenix, ...}: {
    kubernetes.resources.deployments.beszel-hub = {
      metadata.namespace = "monitoring";
      spec.template.spec.automountServiceAccountToken = false;
    };

    kubernetes.helm.releases.beszel-hub = {
      namespace = "monitoring"; # Smoke-test pods are Helm hooks; they must not land in the manifests.
      noHooks = true;
      chart = kubenix.lib.helm.fetch {
        chartUrl = "oci://ghcr.io/henrygd/beszel-charts/beszel-hub";
        chart = "beszel-hub";
        version = "0.1.11";
        sha256 = "v4wfmfHrejixl2s1+Hin/hQL5E6Oqhpuh6saAQkqpg8=";
      };
      values = {
        fullnameOverride = "beszel-hub";
        image.tag = "0.21.2";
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
          readOnlyRootFilesystem = true;
          capabilities.drop = ["ALL"];
        };
        volumes = [
          {
            name = "tmp";
            emptyDir = {};
          }
        ];
        volumeMounts = [
          {
            name = "tmp";
            mountPath = "/tmp";
          }
        ];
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
