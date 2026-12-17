_: {
  # The chart ships no CRD, so this vendored copy stays. It matches the operator
  # 1.12.1 that chart 2.4.3 deploys.
  flake.k8sFiles.onepassword-crd = builtins.readFile ./_onepassword/onepassworditems.yaml;

  flake.k8sModules.onepassword = {kubenix, ...}: {
    kubernetes.resources = {
      namespaces.onepassword = {};

      # Both Secrets hold key material the operator cannot give itself. They are
      # created by hand, so Flux skips them instead of emptying them every cycle.
      secrets = {
        "1pass-connect" = {
          metadata = {
            namespace = "onepassword";
            annotations."kustomize.toolkit.fluxcd.io/reconcile" = "disabled";
          };
          type = "Opaque";
        };
        "1pass-operator" = {
          metadata = {
            namespace = "onepassword";
            annotations."kustomize.toolkit.fluxcd.io/reconcile" = "disabled";
          };
          type = "Opaque";
        };
      };

      deployments.onepassword-connect = {
        metadata.namespace = "onepassword";
        spec.template.spec.automountServiceAccountToken = false;
      };
    };

    # connect-api, connect-sync and the operator, wired the way the authors wire them.
    kubernetes.helm.releases.onepassword = {
      namespace = "onepassword";
      # Smoke-test pods are Helm hooks; they must not land in the manifests.
      noHooks = true;
      chart = kubenix.lib.helm.fetch {
        repo = "https://1password.github.io/connect-helm-charts";
        chart = "connect";
        version = "2.4.3";
        sha256 = "I5R1mGfrz8NQvxEombnr34o82Jc7LrG6X3oMYvKsRpU=";
      };
      values = {
        connect = {
          credentialsName = "1pass-connect";
          # The chart writes bare numbers, which fail the schema; give it quantities.
          api.resources = {
            requests = {
              cpu = "100m";
              memory = "128Mi";
            };
            limits = {
              cpu = "200m";
              memory = "256Mi";
            };
          };
          sync.resources = {
            requests = {
              cpu = "50m";
              memory = "64Mi";
            };
            limits = {
              cpu = "200m";
              memory = "256Mi";
            };
          };
          api.serviceMonitor.enabled = false;
          hpa.enabled = false;
        };
        operator = {
          create = true;
          autoRestart = true;
          resources = {
            requests = {
              cpu = "20m";
              memory = "64Mi";
            };
            limits = {
              cpu = "200m";
              memory = "256Mi";
            };
          };
          token = {
            name = "1pass-operator";
            key = "token";
          };
          hpa.enabled = false;
        };
      };
    };
  };
}
