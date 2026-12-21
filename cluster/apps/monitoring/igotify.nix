_: {
  flake.k8sModules.igotify = {config, ...}: let
    host = "igotify.${config.homelab.zone.ext}";
  in {
    kubernetes.resources = {
      persistentVolumeClaims.igotify-data = {
        metadata.namespace = "monitoring";
        metadata.annotations."k8up.io/backup" = "true";
        spec = {
          accessModes = ["ReadWriteOnce"];
          storageClassName = "local-path";
          resources.requests.storage = "1Gi";
        };
      };

      deployments.igotify = {
        metadata.namespace = "monitoring";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "igotify";
          template = {
            metadata.labels.app = "igotify";
            spec = {
              automountServiceAccountToken = false;
              securityContext = {
                runAsNonRoot = true;
                runAsUser = 65532;
                runAsGroup = 65532;
                fsGroup = 65532;
                seccompProfile.type = "RuntimeDefault";
              };
              containers.igotify = {
                image = "ghcr.io/androidseb25/igotify-notification-assist:v1.6.1.1@sha256:0b1e9181290819305a28963ad0bdd650d72a19cc27d01070382973fa1436cf68";
                env = [
                  {
                    name = "ENABLE_CONSOLE_LOG";
                    value = "true";
                  }
                  {
                    name = "ENABLE_USER_UI";
                    value = "true";
                  }
                  {
                    name = "ENABLE_SCALAR_UI";
                    value = "false";
                  }
                  {
                    # Empty disables device registration, so the iOS app cannot register.
                    # First URL is the one the app uses; token check goes to the Service.
                    name = "GOTIFY_REGISTRATION_URLS";
                    value = "https://gotify.${config.homelab.zone.ext}|http://gotify.monitoring.svc.cluster.local";
                  }
                  {
                    # Configured in the UI: gotify URL and client tokens.
                    name = "GOTIFY_URLS";
                    value = "";
                  }
                  {
                    name = "GOTIFY_CLIENT_TOKENS";
                    value = "";
                  }
                  {
                    name = "SECNTFY_TOKENS";
                    value = "";
                  }
                ];
                ports.http.containerPort = 8080;
                volumeMounts = [
                  {
                    name = "data";
                    mountPath = "/app/data";
                  }
                ];
                readinessProbe.httpGet = {
                  path = "/Version";
                  port = 8080;
                };
                livenessProbe.httpGet = {
                  path = "/Version";
                  port = 8080;
                };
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
                    cpu = "300m";
                    memory = "256Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "data";
                  persistentVolumeClaim.claimName = "igotify-data";
                }
              ];
            };
          };
        };
      };

      services.igotify = {
        metadata.namespace = "monitoring";
        spec = {
          selector.app = "igotify";
          ports.http = {
            port = 8080;
            targetPort = 8080;
          };
        };
      };

      ingresses.igotify = {
        metadata.namespace = "monitoring";
        spec = {
          ingressClassName = "traefik";
          tls = [{hosts = [host];}];
          rules = [
            {
              inherit host;
              http.paths = [
                {
                  path = "/";
                  pathType = "Prefix";
                  backend.service = {
                    name = "igotify-anubis";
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
