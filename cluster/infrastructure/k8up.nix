{lib, ...}: let
  # k8up backs up the PersistentVolumeClaims of the namespace its Schedule lives
  # in, and reads the repository credentials from there too, so each namespace
  # that holds state gets a Schedule and a Secret of its own.
  namespaces = ["auth" "monitoring" "traefik" "homeassistant" "unifi"];

  secretName = ns: "k8up-${ns}";

  schedule = index: ns: {
    apiVersion = "k8up.io/v1";
    kind = "Schedule";
    metadata = {
      name = "cluster";
      namespace = ns;
    };
    spec = {
      backend = {
        repoPasswordSecretRef = {
          name = secretName ns;
          key = "repo-password";
        };
        s3 = {
          endpoint = "s3.eu-central-003.backblazeb2.com";
          bucket = "kuipr-restic";
          accessKeyIDSecretRef = {
            name = secretName ns;
            key = "access-key-id";
          };
          secretAccessKeySecretRef = {
            name = secretName ns;
            key = "secret-access-key";
          };
        };
      };
      # Only PVCs annotated k8up.io/backup=true are taken.
      # Backblaze returns 429 on simultaneous backups; start one namespace every ten minutes.
      backup = {
        schedule = "${toString (index * 10)} 2 * * *";
      };
      prune = {
        # restic prune takes an exclusive lock and fails if another namespace holds it.
        schedule = "${toString (index * 10)} 4 * * 0";
        # Retention belongs to prune in this version, not to backup.
        retention = {
          keepDaily = 7;
          keepWeekly = 4;
          keepMonthly = 6;
        };
      };
      # restic check takes an exclusive lock and fails at once if another namespace holds it.
      check.schedule = "${toString (index * 10)} 5 * * 0";
      # Without a limit the operator keeps every job it ever started.
      successfulJobsHistoryLimit = 1;
      failedJobsHistoryLimit = 1;
    };
  };
in {
  flake.k8sDocs.k8up-schedules = lib.imap0 schedule namespaces;

  flake.k8sModules.k8up = {kubenix, ...}: {
    kubernetes.resources = {
      namespaces.k8up = {};

      # k8up's chart deletes leftover pod-executor RBAC in a post-install hook.
      # There are no hooks here, so the same loop runs as a Job of its own.
      serviceAccounts.k8up-cleanup.metadata.namespace = "k8up";

      clusterRoles.k8up-cleanup.rules = [
        {
          apiGroups = [""];
          resources = ["namespaces"];
          verbs = ["get" "list"];
        }
        {
          apiGroups = ["rbac.authorization.k8s.io"];
          resources = ["roles" "rolebindings"];
          verbs = ["delete"];
        }
      ];

      clusterRoleBindings.k8up-cleanup = {
        roleRef = {
          apiGroup = "rbac.authorization.k8s.io";
          kind = "ClusterRole";
          name = "k8up-cleanup";
        };
        subjects = [
          {
            kind = "ServiceAccount";
            name = "k8up-cleanup";
            namespace = "k8up";
          }
        ];
      };

      jobs.k8up-cleanup = {
        metadata.namespace = "k8up";
        spec = {
          backoffLimit = 1;
          # A completed Job is immutable; the TTL lets Flux replace it on an image change.
          ttlSecondsAfterFinished = 600;
          template.spec = {
            restartPolicy = "Never";
            serviceAccountName = "k8up-cleanup";
            automountServiceAccountToken = true;
            securityContext = {
              runAsNonRoot = true;
              runAsUser = 65532;
              seccompProfile.type = "RuntimeDefault";
            };
            containers.cleanup = {
              image = "ghcr.io/k8up-io/k8up:v2.16.1@sha256:f59bfa37c51511d5ad67e53816fb55c62d0e6411890e59bb6b965923129f30b5";
              command = ["/bin/sh" "-c"];
              args = [
                ''
                  set -eo pipefail
                  for ns in $(kubectl get namespace -o jsonpath='{.items[*].metadata.name}'); do
                    kubectl -n "$ns" delete rolebinding pod-executor-namespaced --ignore-not-found
                    kubectl -n "$ns" delete role pod-executor --ignore-not-found
                  done
                ''
              ];
              securityContext = {
                allowPrivilegeEscalation = false;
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
          };
        };
      };

      onePasswordItems = lib.genAttrs (map secretName namespaces) (name: {
        metadata.namespace = lib.removePrefix "k8up-" name;
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/lexjcrea3ysdctst5nobvgudey";
      });

      deployments.k8up = {
        metadata.namespace = "k8up";
        spec.template.spec.containers.k8up-operator.readinessProbe = {
          httpGet = {
            path = "/metrics";
            port = "http";
          };
          initialDelaySeconds = 10;
          periodSeconds = 10;
        };
      };
    };

    # PVC backup: restic repositories on B2, one per namespace. hostPath data
    # (music, paperless, ollama models) is not a PVC and stays with the restic
    # unit on the node.
    kubernetes.helm.releases.k8up = {
      namespace = "k8up";
      noHooks = true;
      # Its own CRDs live in the chart; without them the Schedules cannot apply.
      # Helm never upgrades them, so a chart bump needs eyeballing.
      includeCRDs = true;
      chart = kubenix.lib.helm.fetch {
        repo = "https://k8up-io.github.io/k8up";
        chart = "k8up";
        version = "4.10.1";
        sha256 = "nYzhGeDWDGW39+CFll/h1snD322L+B7x7zEZ1h25ntQ=";
      };
      values = {
        replicaCount = 1;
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
        resources = {
          requests = {
            cpu = "20m";
            memory = "128Mi";
          };
          limits = {
            cpu = "500m";
            memory = "512Mi";
          };
        };
      };
    };
  };
}
