_: let
  # One application per producer. Icons come from the selfh.st set through
  # jsDelivr, the same source the old host unit used.
  apps = {
    "comin-sorbet" = {
      icon = "nixos";
      description = "Deployment notifications for sorbet";
    };
    "comin-eclair" = {
      icon = "nixos";
      description = "Deployment notifications for eclair";
    };
    aurral = {
      icon = "aurral";
      description = "Music library sync";
    };
    tidarr = {
      icon = "tidarr";
      description = "Tidal downloads";
    };
    beszel = {
      icon = "beszel";
      description = "Host monitoring alerts";
    };
    kubewatch = {
      icon = "kubernetes";
      description = "Kubernetes incidents";
    };
    healthchecks = {
      icon = "healthchecks";
      description = "Dead man's switch";
    };
    gatus = {
      icon = "gatus";
      description = "Uptime checks";
    };
  };

  script = builtins.readFile ../../../apps/gotify-provision/apply.sh;
in {
  flake.k8sModules.gotify-provision = _: {
    kubernetes.resources = {
      configMaps.gotify-provision = {
        metadata.namespace = "monitoring";
        data."apply.sh" = script;
      };

      # The Job writes the tokens it mints into this Secret, so a pod can use one
      # without reaching for the host. Flux does not manage it.
      roles.gotify-provision = {
        metadata.namespace = "monitoring";
        rules = [
          {
            apiGroups = [""];
            resources = ["secrets"];
            verbs = ["get" "create" "patch" "update"];
          }
        ];
      };

      roleBindings.gotify-provision = {
        metadata.namespace = "monitoring";
        roleRef = {
          apiGroup = "rbac.authorization.k8s.io";
          kind = "Role";
          name = "gotify-provision";
        };
        subjects = [
          {
            kind = "ServiceAccount";
            name = "gotify-provision";
            namespace = "monitoring";
          }
        ];
      };

      serviceAccounts.gotify-provision.metadata.namespace = "monitoring";

      cronJobs.gotify-provision = {
        metadata.namespace = "monitoring";
        spec = {
          schedule = "*/15 * * * *";
          concurrencyPolicy = "Forbid";
          # A CronJob never rewrites an existing Job, so stale ones would sit here
          # forever. Keep one success and two failures, then drop them.
          successfulJobsHistoryLimit = 1;
          failedJobsHistoryLimit = 2;
          jobTemplate.spec = {
            backoffLimit = 1;
            # kubenix 1.36 knows the field on the Job, not on the CronJob.
            ttlSecondsAfterFinished = 600;
            template = {
              metadata.labels.app = "gotify-provision";
              spec = {
                restartPolicy = "Never";
                serviceAccountName = "gotify-provision";
                # runAsUser is per container: the init container needs root for the
                # chown, the reconciler must not have it.
                securityContext.seccompProfile.type = "RuntimeDefault";
                initContainers.prepare = {
                  image = "docker.io/library/busybox:1.38@sha256:850f8d5ddea5167d5818f023fbbf809d9dcffc9d3c844e597e26b27b401ab7d5";
                  # The hostPath arrives owned by root, and fsGroup does not apply to it.
                  command = ["sh" "-c" "chown -R 65532:65532 /tokens"];
                  securityContext = {
                    runAsUser = 0;
                    runAsNonRoot = false;
                  };
                  volumeMounts = [
                    {
                      name = "tokens";
                      mountPath = "/tokens";
                    }
                  ];
                  resources = {
                    requests = {
                      cpu = "5m";
                      memory = "16Mi";
                    };
                    limits = {
                      cpu = "100m";
                      memory = "32Mi";
                    };
                  };
                };
                containers.provision = {
                  # Ships curl, jq and kubectl; no image of our own to maintain.
                  image = "ghcr.io/k8up-io/k8up:v2.16.1@sha256:f59bfa37c51511d5ad67e53816fb55c62d0e6411890e59bb6b965923129f30b5";
                  command = ["/bin/sh" "/scripts/apply.sh"];
                  env = [
                    {
                      name = "GOTIFY_BASE_URL";
                      value = "http://gotify.monitoring.svc.cluster.local";
                    }
                    {
                      name = "GOTIFY_APPS_JSON";
                      value = builtins.toJSON apps;
                    }
                    {
                      name = "GOTIFY_USER_NAME";
                      value = "daniel";
                    }
                    {
                      name = "TOKEN_DIR";
                      value = "/tokens";
                    }
                    {
                      name = "TOKEN_SECRET";
                      value = "gotify-app-tokens";
                    }
                    {
                      name = "POD_NAMESPACE";
                      value = "monitoring";
                    }
                    {
                      name = "GOTIFY_DEFAULTUSER_PASS";
                      valueFrom.secretKeyRef = {
                        name = "gotify";
                        key = "GOTIFY_DEFAULTUSER_PASS";
                      };
                    }
                    {
                      # Apps land under daniel once this exists; without it they
                      # belong to admin.
                      name = "GOTIFY_PROVISION_USER_PASS";
                      valueFrom.secretKeyRef = {
                        name = "gotify";
                        key = "GOTIFY_PROVISION_USER_PASS";
                        optional = true;
                      };
                    }
                  ];
                  volumeMounts = [
                    {
                      name = "script";
                      mountPath = "/scripts";
                      readOnly = true;
                    }
                    {
                      # comin runs on the node and reads its token from here.
                      name = "tokens";
                      mountPath = "/tokens";
                    }
                  ];
                  securityContext = {
                    runAsNonRoot = true;
                    runAsUser = 65532;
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
                volumes = [
                  {
                    name = "script";
                    configMap.name = "gotify-provision";
                  }
                  {
                    name = "tokens";
                    hostPath = {
                      path = "/var/lib/gotify-provision";
                      type = "DirectoryOrCreate";
                    };
                  }
                ];
              };
            };
          };
        };
      };
    };
  };
}
