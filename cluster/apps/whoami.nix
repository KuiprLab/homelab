_: {
  flake.k8sModules.whoami = {config, ...}: let
    host = "whoami.${config.homelab.zone.int}";
  in {
    kubernetes.resources = {
      namespaces.whoami = {};

      deployments.whoami = {
        metadata.namespace = "whoami";
        spec = {
          replicas = 1;
          selector.matchLabels.app = "whoami";
          template = {
            metadata.labels.app = "whoami";
            spec = {
              automountServiceAccountToken = false;
              securityContext = {
                runAsNonRoot = true;
                runAsUser = 65532;
                runAsGroup = 65532;
                seccompProfile.type = "RuntimeDefault";
              };
              containers.whoami = {
                image = "docker.io/traefik/whoami:v1.10@sha256:1699d99cb4b9acc17f74ca670b3d8d0b7ba27c948b3445f0593b58ebece92f04";
                args = ["-port=8080"];
                ports.http.containerPort = 8080;
                securityContext = {
                  allowPrivilegeEscalation = false;
                  readOnlyRootFilesystem = true;
                  capabilities.drop = ["ALL"];
                };
                readinessProbe.httpGet = {
                  path = "/";
                  port = 8080;
                };
                livenessProbe.httpGet = {
                  path = "/";
                  port = 8080;
                };
                resources = {
                  requests = {
                    cpu = "10m";
                    memory = "16Mi";
                  };
                  limits = {
                    cpu = "100m";
                    memory = "64Mi";
                  };
                };
              };
            };
          };
        };
      };

      services.whoami = {
        metadata.namespace = "whoami";
        spec = {
          selector.app = "whoami";
          ports.http = {
            port = 80;
            targetPort = 8080;
          };
        };
      };

      ingresses.whoami = {
        metadata.namespace = "whoami";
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
                    name = "whoami";
                    port.number = 80;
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
