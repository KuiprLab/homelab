_: {
  flake.k8sModules.kwatch = {
    config,
    kubenix,
    lib,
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
      upgrader:
        disableUpdateCheck: true
      alert:
        gotify:
          url: http://gotify.monitoring.svc.cluster.local
          token: ''${file:/tokens/kwatch}
    '';
  in {
    kubernetes = {
      resources = {
        secrets.kwatch = {
          metadata.namespace = "monitoring";
          stringData."config.yaml" = configYaml;
        };

        # The chart derives its ClusterRole from the mode, and least-privilege reports 22
        # kinds as permission_denied. Replace the rules with the chart's own full set,
        # which covers custom resources without granting a single write verb. RBAC cannot
        # subtract one resource from a wildcard, so this also permits reading Secrets;
        # the config below stops kwatch from watching them.
        clusterRoles."kwatch-monitoring".rules = lib.mkForce [
          {
            apiGroups = ["*"];
            resources = ["*"];
            verbs = ["list" "watch"];
          }
          {
            apiGroups = [""];
            resources = ["namespaces" "nodes"];
            verbs = ["get"];
          }
          {
            apiGroups = [""];
            resources = ["nodes/stats" "nodes/metrics" "pods/log"];
            verbs = ["get"];
          }
          {
            apiGroups = ["authorization.k8s.io"];
            resources = ["selfsubjectaccessreviews"];
            verbs = ["create"];
          }
        ];

        # The provisioner mints the token on its own schedule, so a fresh apply starts
        # kwatch before the file exists and it exits on a config error. The chart has no
        # init container value, so the object is patched here.
        deployments.kwatch.spec.template.spec.initContainers.wait-for-token = {
          image = "docker.io/library/busybox:1.38@sha256:a46257e06c82ad85242d0d38077d0a52d9896389ca60a1a59d3463db586e5fa4";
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
          rbac.mode = "least-privilege";
          # kwatch never lists a Secret. The certificate and dangling-reference checks
          # report that they cannot verify.
          watch.secrets = false;
          # No KwatchConfig overlay, so the chart drops that Role and its watch.
          config.crd.enabled = false;
          # Egress is what kwatch needs and nothing else. The policy sees the address
          # after the service rewrites it, so DNS means the CoreDNS pod on the cluster
          # range, and the API server means the node on 6443. Both ranges are the k3s
          # defaults; hosts/sorbet/_k3s.nix does not override them.
          networkPolicy = {
            enabled = true;
            allowDefaults = false;
            ingress = [
              {
                from = [
                  {
                    namespaceSelector.matchLabels."kubernetes.io/metadata.name" = "monitoring";
                  }
                ];
                ports = [
                  {
                    protocol = "TCP";
                    port = 8060;
                  }
                ];
              }
            ];
            egress = [
              {
                to = [
                  {ipBlock.cidr = "10.42.0.0/16";}
                  {ipBlock.cidr = "10.43.0.0/16";}
                ];
                ports = [
                  {
                    protocol = "UDP";
                    port = 53;
                  }
                  {
                    protocol = "TCP";
                    port = 53;
                  }
                ];
              }
              {
                # 6443 is the node that serves the API, 10250 the kubelet for node stats.
                ports = [
                  {
                    protocol = "TCP";
                    port = 6443;
                  }
                  {
                    protocol = "TCP";
                    port = 10250;
                  }
                ];
              }
              {
                to = [
                  {
                    namespaceSelector.matchLabels."kubernetes.io/metadata.name" = "monitoring";
                    podSelector.matchLabels.app = "gotify";
                  }
                ];
                ports = [
                  {
                    protocol = "TCP";
                    port = 8080;
                  }
                ];
              }
            ];
          };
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
    };
  };
}
