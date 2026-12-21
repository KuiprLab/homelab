_: {
  flake.k8sModules.kubewatch = {config, ...}: let
    env = config.homelab.env;
    clusterName =
      if env == "dev"
      then "sorbet-dev"
      else "sorbet";

    kubewatchConfig = ''
      handler:
        cloudevent:
          url: http://127.0.0.1:8080/
      namespace: ""
      resource:
        coreevent: true
    '';

    bridge = builtins.readFile ../../../apps/kubewatch-bridge/forward.py;
  in {
    kubernetes.resources = {
      configMaps.kubewatch = {
        metadata.namespace = "monitoring";
        data.".kubewatch.yaml" = kubewatchConfig;
      };

      configMaps.kubewatch-bridge = {
        metadata.namespace = "monitoring";
        data."forward.py" = bridge;
      };

      serviceAccounts.kubewatch.metadata.namespace = "monitoring";

      clusterRoles.kubewatch.rules = [
        {
          apiGroups = [""];
          resources = ["events"];
          verbs = ["get" "list" "watch"];
        }
      ];

      clusterRoleBindings.kubewatch = {
        roleRef = {
          apiGroup = "rbac.authorization.k8s.io";
          kind = "ClusterRole";
          name = "kubewatch";
        };
        subjects = [
          {
            kind = "ServiceAccount";
            name = "kubewatch";
            namespace = "monitoring";
          }
        ];
      };

      deployments.kubewatch = {
        metadata.namespace = "monitoring";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "kubewatch";
          template = {
            metadata.labels.app = "kubewatch";
            spec = {
              serviceAccountName = "kubewatch";
              securityContext = {
                runAsNonRoot = true;
                runAsUser = 65532;
                runAsGroup = 65532;
                fsGroup = 65532;
                seccompProfile.type = "RuntimeDefault";
              };
              containers.kubewatch = {
                image = "docker.io/robustadev/kubewatch:v2.17.0@sha256:7dff42904216a292da2fac857a76e23c4d4f40be2df704f7e1f9d83e04b7d075";
                env = [
                  {
                    name = "KW_CONFIG";
                    value = "/etc/kubewatch";
                  }
                  {
                    name = "LISTEN_ADDRESS";
                    value = "127.0.0.1:2112";
                  }
                ];
                volumeMounts = [
                  {
                    name = "config";
                    mountPath = "/etc/kubewatch";
                    readOnly = true;
                  }
                ];
                securityContext = {
                  allowPrivilegeEscalation = false;
                  readOnlyRootFilesystem = true;
                  capabilities.drop = ["ALL"];
                };
                resources = {
                  requests = {
                    cpu = "10m";
                    memory = "64Mi";
                  };
                  limits = {
                    cpu = "200m";
                    memory = "256Mi";
                  };
                };
              };
              containers.bridge = {
                image = "docker.io/library/python:3.15-alpine@sha256:13776e2caf0d34b5e76aedb7cec8682d4912b694e2cfda15ec7391124c1d211b";
                command = ["python3" "/app/forward.py"];
                env = [
                  {
                    name = "GOTIFY_URL";
                    value = "http://gotify.monitoring.svc.cluster.local/message";
                  }
                  {
                    name = "GOTIFY_TOKEN_FILE";
                    value = "/tokens/kubewatch";
                  }
                  {
                    name = "CLUSTER_NAME";
                    value = clusterName;
                  }
                  {
                    name = "PYTHONDONTWRITEBYTECODE";
                    value = "1";
                  }
                  {
                    name = "PYTHONUNBUFFERED";
                    value = "1";
                  }
                ];
                volumeMounts = [
                  {
                    name = "bridge";
                    mountPath = "/app";
                    readOnly = true;
                  }
                  {
                    name = "gotify-token";
                    mountPath = "/tokens";
                    readOnly = true;
                  }
                ];
                securityContext = {
                  allowPrivilegeEscalation = false;
                  readOnlyRootFilesystem = true;
                  capabilities.drop = ["ALL"];
                };
                resources = {
                  requests = {
                    cpu = "5m";
                    memory = "32Mi";
                  };
                  limits = {
                    cpu = "100m";
                    memory = "96Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "config";
                  configMap.name = "kubewatch";
                }
                {
                  name = "bridge";
                  configMap.name = "kubewatch-bridge";
                }
                {
                  name = "gotify-token";
                  secret = {
                    secretName = "gotify-app-tokens";
                    optional = true;
                  };
                }
              ];
            };
          };
        };
      };

      # Egress is DNS, the API server, and Gotify. The policy sees the address
      # after the service rewrites it: CoreDNS on the cluster range, the API
      # server on node port 6443, and Gotify on pod port 8080. Both ranges are
      # the k3s defaults; hosts/sorbet/_k3s.nix does not override them.
      networkPolicies.kubewatch = {
        metadata.namespace = "monitoring";
        spec = {
          podSelector.matchLabels.app = "kubewatch";
          policyTypes = ["Ingress" "Egress"];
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
              ports = [
                {
                  protocol = "TCP";
                  port = 6443;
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
      };
    };
  };
}
