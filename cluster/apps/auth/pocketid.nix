_: {
  flake.k8sModules.pocketid = {config, ...}: let
    host = "id.${config.homelab.zone.ext}";
  in {
    kubernetes.resources = {
      persistentVolumeClaims.pocket-id-data = {
        metadata.namespace = "auth";
        metadata.annotations."k8up.io/backup" = "true";
        spec = {
          accessModes = ["ReadWriteOnce"];
          storageClassName = "local-path";
          resources.requests.storage = "1Gi";
        };
      };

      onePasswordItems.pocket-id = {
        metadata.namespace = "auth";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/rx2t7iev6ldbh4uoenlxjrzwqe";
      };

      deployments.pocket-id = {
        metadata.namespace = "auth";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "pocket-id";
          template = {
            metadata.labels.app = "pocket-id";
            spec = {
              automountServiceAccountToken = false;
              securityContext = {
                runAsNonRoot = true;
                runAsUser = 65532;
                runAsGroup = 65532;
                fsGroup = 65532;
                seccompProfile.type = "RuntimeDefault";
              };
              containers.pocket-id = {
                image = "docker.io/pocketid/pocket-id:v3.2.0@sha256:991ce5abd0f42214ae9f1d988860bcf86e3bdfec0abd9c6236fcba8e3719cba1";
                # ENCRYPTION_KEY comes from the 1Password item.
                envFrom = [{secretRef.name = "pocket-id";}];
                env = [
                  {
                    # Must match the Ingress host, or the OIDC redirects point elsewhere.
                    name = "APP_URL";
                    value = "https://${host}";
                  }
                  {
                    # Admin API key for declarative setups; the operator uses the same Secret.
                    name = "STATIC_API_KEY";
                    valueFrom.secretKeyRef = {
                      name = "pocket-id-static-api-key";
                      key = "STATIC_API_KEY";
                    };
                  }
                ];
                ports.http.containerPort = 1411;
                volumeMounts = [
                  {
                    name = "data";
                    mountPath = "/app/data";
                  }
                  {
                    name = "tmp";
                    mountPath = "/tmp";
                  }
                ];
                # The image ships its own health subcommand; there is no HTTP probe path.
                readinessProbe.exec.command = ["/app/pocket-id" "healthcheck"];
                livenessProbe.exec.command = ["/app/pocket-id" "healthcheck"];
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
                    cpu = "300m";
                    memory = "256Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "data";
                  persistentVolumeClaim.claimName = "pocket-id-data";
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

      services.pocket-id = {
        metadata.namespace = "auth";
        spec = {
          selector.app = "pocket-id";
          ports.http = {
            port = 1411;
            targetPort = 1411;
          };
        };
      };

      ingresses.pocket-id = {
        metadata.namespace = "auth";
        spec = {
          ingressClassName = "traefik";
          # Serves the wildcard certificate from acme.json over SNI.
          tls = [{hosts = [host];}];
          rules = [
            {
              inherit host;
              http.paths = [
                {
                  path = "/";
                  pathType = "Prefix";
                  backend.service = {
                    name = "pocket-id-anubis";
                    port.number = 8080;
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
