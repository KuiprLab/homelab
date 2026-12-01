_: {
  flake.k8sModules.kwatch = {
    config,
    kubenix,
    ...
  }: let
    env = config.homelab.env;
    clusterName =
      if env == "dev"
      then "sorbet-dev"
      else "sorbet";

    # kwatch reads every credential from a mounted Secret, so its whole config lives
    # in one. Only the gotify token is secret, and the provisioner mints that.
    configYaml = ''
      app:
        clusterName: ${clusterName}
        environment: ${
        if env == "dev"
        then "non-production"
        else "production"
      }
        communityProvider: gotify
      telemetry:
        enabled: false
      alert:
        gotify:
          url: http://gotify.monitoring.svc.cluster.local
          token: ''${file:/tokens/kwatch}
    '';
  in {
    kubernetes = {
      resources.secrets.kwatch = {
        metadata.namespace = "monitoring";
        stringData."config.yaml" = configYaml;
      };

      # The upstream chart owns the Deployment, PVC, RBAC and the KwatchConfig CRD.
      helm.releases.kwatch = {
        namespace = "monitoring";
        # The chart puts its control-plane lease Role in kube-system under the same
        # name it uses elsewhere; a blanket namespace override collides with it.
        overrideNamespace = false;
        chart = kubenix.lib.helm.fetch {
          repo = "https://kwatch.dev/charts";
          chart = "kwatch";
          version = "1.3.0";
          sha256 = "CwQZBpobhrwSspVJkmyYCXbdijrtT74tUa/A5Wny1tg=";
        };
        values = {
          fullnameOverride = "kwatch";
          configSecretName = "kwatch";
          # Least privilege leaves 65 kinds unwatched, so a CRD failure is invisible.
          rbac.mode = "full";
          # full mode cannot exclude one resource from its wildcard, so the secret
          # watch has to stay on or 65 kinds report permission_denied. Values are
          # hashed in the informer cache, never stored or sent.
          watch.secrets = true;
          persistence = {
            size = "2Gi";
            storageClass = "local-path";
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
          extraVolumes = [
            {
              name = "gotify-token";
              secret.secretName = "gotify-app-tokens";
            }
          ];
          extraVolumeMounts = [
            {
              name = "gotify-token";
              mountPath = "/tokens";
            }
          ];
        };
      };

      # The provisioner mints the token on its own schedule, so a fresh apply starts
      # kwatch before the file exists and it exits on a config error. The chart has no
      # init container value, so the object is patched here.
      resources.deployments.kwatch.spec.template.spec.initContainers.wait-for-token = {
        image = "docker.io/library/busybox:1.37";
        command = ["sh" "-c" "until [ -s /tokens/kwatch ]; do sleep 5; done"];
        securityContext = {
          runAsUser = 1000;
          runAsGroup = 1000;
          runAsNonRoot = true;
          allowPrivilegeEscalation = false;
          readOnlyRootFilesystem = true;
          capabilities.drop = ["ALL"];
          seccompProfile.type = "RuntimeDefault";
        };
        volumeMounts = [
          {
            name = "gotify-token";
            mountPath = "/tokens";
            readOnly = true;
          }
        ];
        resources = {
          requests = {
            cpu = "5m";
            memory = "8Mi";
          };
          limits = {
            cpu = "50m";
            memory = "16Mi";
          };
        };
      };
    };
  };
}
