_: let
  beszel = import ../../../modules/_beszel.nix;
in {
  # One agent per node, on the host network so it can read the node's own
  # /proc and /sys. It dials out to the hub, so no host port is published.
  flake.k8sModules.beszel-agent = _: {
    kubernetes.resources = {
      onePasswordItems.beszel-agent = {
        metadata.namespace = "monitoring";
        spec.itemPath = beszel.agentTokenItem;
      };

      daemonSets.beszel-agent = {
        metadata.namespace = "monitoring";
        spec = {
          selector.matchLabels.app = "beszel-agent";
          template = {
            metadata.labels.app = "beszel-agent";
            spec = {
              hostNetwork = true;
              hostPID = true;
              # hostNetwork would use the node resolver; this keeps CoreDNS for service names.
              dnsPolicy = "ClusterFirstWithHostNet";
              automountServiceAccountToken = false;
              tolerations = [
                {
                  key = "node-role.kubernetes.io/control-plane";
                  operator = "Exists";
                  effect = "NoSchedule";
                }
              ];
              containers.beszel-agent = {
                image = "docker.io/henrygd/beszel-agent:0.21.2@sha256:343254226ae57a5cc6f8c23c755b1464730aba2abc7043116a2e222711ec6e1a";
                env = [
                  {
                    name = "HUB_URL";
                    value = "http://beszel-hub.monitoring.svc.cluster.local:8090";
                  }
                  {
                    # The hub public key, derived from id_ed25519 in beszel-hub-data.
                    # It changes if that volume is lost, so regenerate it then.
                    name = "KEY";
                    value = beszel.key;
                  }
                  {
                    # Optional: the agent starts before the token exists and retries.
                    name = "TOKEN";
                    valueFrom.secretKeyRef = {
                      name = "beszel-agent";
                      key = "TOKEN";
                      optional = true;
                    };
                  }
                  {
                    name = "LISTEN";
                    value = "45876";
                  }
                  {
                    # Without a data dir the agent mints a new fingerprint on every
                    # start and the hub registers a new system each time.
                    name = "DATA_DIR";
                    value = "/data";
                  }
                ];
                ports.extra.containerPort = 45876;
                volumeMounts = [
                  {
                    name = "data";
                    mountPath = "/data";
                  }
                  {
                    name = "tmp";
                    mountPath = "/tmp";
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
                    memory = "32Mi";
                  };
                  limits = {
                    cpu = "200m";
                    memory = "128Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "data";
                  hostPath = {
                    path = "/var/lib/private/beszel-agent";
                    type = "DirectoryOrCreate";
                  };
                }
                {
                  name = "tmp";
                  emptyDir = {};
                }
              ];
            };
          };
        };
      };
    };
  };
}
