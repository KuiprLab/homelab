_: {
  flake.k8sModules.beszel-hub = _: {
    kubernetes.resources = {
      persistentVolumeClaims.beszel-hub-data = {
        metadata.namespace = "monitoring";
        spec = {
          accessModes = ["ReadWriteOnce"];
          storageClassName = "local-path";
          resources.requests.storage = "2Gi";
        };
      };

      onePasswordItems.beszel-hub = {
        metadata.namespace = "monitoring";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/ewrsllnfcrw4bhjknf5yegsfpi";
      };

      deployments.beszel-hub = {
        metadata.namespace = "monitoring";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "beszel-hub";
          template = {
            metadata.labels.app = "beszel-hub";
            spec = {
              automountServiceAccountToken = false;
              securityContext = {
                runAsNonRoot = true;
                runAsUser = 65532;
                runAsGroup = 65532;
                fsGroup = 65532;
                seccompProfile.type = "RuntimeDefault";
              };
              containers.beszel-hub = {
                image = "docker.io/henrygd/beszel:0.21.2";
                env = [
                  {
                    name = "DATA_DIR";
                    value = "/beszel_data";
                  }
                  {
                    name = "DISABLE_SSH";
                    value = "true";
                  }
                  {
                    name = "USER_CREATION";
                    value = "true";
                  }
                  {
                    # SSO only: the PocketBase superuser at /_/ stays the way back in.
                    name = "DISABLE_PASSWORD_AUTH";
                    value = "true";
                  }
                ];
                ports.http.containerPort = 8090;
                volumeMounts = [
                  {
                    name = "data";
                    mountPath = "/beszel_data";
                  }
                ];
                readinessProbe.httpGet = {
                  path = "/";
                  port = 8090;
                };
                livenessProbe.httpGet = {
                  path = "/";
                  port = 8090;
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
              };
              volumes = [
                {
                  name = "data";
                  persistentVolumeClaim.claimName = "beszel-hub-data";
                }
              ];
            };
          };
        };
      };

      services.beszel-hub = {
        metadata.namespace = "monitoring";
        spec = {
          selector.app = "beszel-hub";
          ports.http = {
            port = 8090;
            targetPort = 8090;
          };
        };
      };

      pocketIDOIDCClients.beszel = {
        metadata.namespace = "monitoring";
        spec = {
          name = "Beszel";
          description = "Host monitoring";
          callbackUrls = ["https://beszel.dev.kuipr.de/api/oauth2-redirect"];
        };
      };

      ingresses.beszel-hub = {
        metadata.namespace = "monitoring";
        spec = {
          ingressClassName = "traefik";
          tls = [{hosts = ["beszel.dev.kuipr.de"];}];
          rules = [
            {
              host = "beszel.dev.kuipr.de";
              http.paths = [
                {
                  path = "/";
                  pathType = "Prefix";
                  backend.service = {
                    name = "beszel-hub";
                    port.number = 8090;
                  };
                }
              ];
            }
          ];
        };
      };
    };
  };
}
