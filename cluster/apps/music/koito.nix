_: {
  flake.k8sModules.koito = {config, ...}: let
    host = "koito.${config.homelab.zone.int}";
  in {
    kubernetes.resources = {
      deployments.koito = {
        metadata.namespace = "music";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "koito";
          template = {
            metadata.labels.app = "koito";
            spec = {
              automountServiceAccountToken = false;
              securityContext.seccompProfile.type = "RuntimeDefault";
              containers.koito = {
                image = "docker.io/gabehf/koito:latest@sha256:3011de405ba2a5c56270928c2b0391add8aa3b3ed68363531b3c64b61f238857";
                env = [
                  {
                    name = "TZ";
                    value = "Europe/Berlin";
                  }
                  {
                    name = "KOITO_DEFAULT_USERNAME";
                    value = "daniel";
                  }
                ];
                ports.http.containerPort = 4110;
                volumeMounts = [
                  {
                    name = "config";
                    mountPath = "/etc/koito";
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
                readinessProbe.httpGet = {
                  path = "/";
                  port = 4110;
                };
                livenessProbe.httpGet = {
                  path = "/";
                  port = 4110;
                };
                resources = {
                  requests = {
                    cpu = "10m";
                    memory = "64Mi";
                  };
                  limits = {
                    cpu = "1";
                    memory = "512Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "config";
                  hostPath = {
                    path = "/var/lib/koito";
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

      services.koito = {
        metadata.namespace = "music";
        spec = {
          selector.app = "koito";
          ports.http = {
            port = 4110;
            targetPort = 4110;
          };
        };
      };

      ingresses.koito = {
        metadata = {
          namespace = "music";
          annotations."traefik.ingress.kubernetes.io/router.middlewares" = "koito-auth@file";
        };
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
                    name = "koito";
                    port.number = 4110;
                  };
                }
              ];
            }
          ];
        };
      };
      # The auth middleware answers 401 on every path it covers, and gatus needs an
      # unauthenticated probe. A longer rule wins over the "/" router above.
      ingresses.koito-health = {
        metadata.namespace = "music";
        spec = {
          ingressClassName = "traefik";
          tls = [{hosts = [host];}];
          rules = [
            {
              inherit host;
              http.paths = [
                {
                  path = "/api/v1/health";
                  pathType = "Exact";
                  backend.service = {
                    name = "koito";
                    port.number = 4110;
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
