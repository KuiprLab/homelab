_: {
  flake.k8sModules.multi-scrobbler = {config, ...}: let
    host = "scrobble.${config.homelab.zone.int}";
  in {
    # TODO: Point multiscrobbler to http://koito.music.svc.cluster.local:4110 instead of external ip so it bypasses
    # forward auth

    kubernetes.resources = {
      onePasswordItems.multi-scrobbler = {
        metadata.namespace = "music";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/wow4vsfbasztjn2miuqtghfm5q";
      };

      deployments.multi-scrobbler = {
        metadata.namespace = "music";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "multi-scrobbler";
          template = {
            metadata.labels.app = "multi-scrobbler";
            spec = {
              automountServiceAccountToken = false;
              securityContext.seccompProfile.type = "RuntimeDefault";
              containers.multi-scrobbler = {
                image = "ghcr.io/foxxmd/multi-scrobbler:latest@sha256:7c4925fd2ea9e50e2ce1926a8e91e45e87a10af5806f53c60ff90018e1d54ad6";
                env = [
                  {
                    name = "TZ";
                    value = "Europe/Berlin";
                  }
                  {
                    name = "BASE_URL";
                    value = "https://${host}";
                  }
                  {
                    name = "AUTH_MODE";
                    value = "disabled";
                  }
                  {
                    name = "NODE_OPTIONS";
                    value = "--dns-result-order=ipv6first";
                  }
                ];
                ports.http.containerPort = 9078;
                volumeMounts = [
                  {
                    name = "config";
                    mountPath = "/config";
                  }
                  {
                    name = "config-file";
                    mountPath = "/config/config.json";
                    subPath = "CONFIG_JSON";
                    readOnly = true;
                  }
                  {
                    name = "tmp";
                    mountPath = "/tmp";
                  }
                ];
                # The image refuses to start unless /config is writable by its user.
                securityContext = {
                  runAsUser = 0;
                  runAsGroup = 0;
                  allowPrivilegeEscalation = false;
                  readOnlyRootFilesystem = true;
                };
                readinessProbe.httpGet = {
                  path = "/";
                  port = 9078;
                };
                livenessProbe.httpGet = {
                  path = "/";
                  port = 9078;
                };
                resources = {
                  requests = {
                    cpu = "10m";
                    memory = "128Mi";
                  };
                  limits = {
                    cpu = "500m";
                    memory = "512Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "config";
                  hostPath = {
                    path = "/var/lib/multi-scrobbler";
                    type = "DirectoryOrCreate";
                  };
                }
                {
                  name = "config-file";
                  secret.secretName = "multi-scrobbler";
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

      services.multi-scrobbler = {
        metadata.namespace = "music";
        spec = {
          selector.app = "multi-scrobbler";
          ports.http = {
            port = 9078;
            targetPort = 9078;
          };
        };
      };

      ingresses.multi-scrobbler = {
        metadata = {
          namespace = "music";
          annotations."traefik.ingress.kubernetes.io/router.middlewares" = "scrobble-auth@file";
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
                    name = "multi-scrobbler";
                    port.number = 9078;
                  };
                }
              ];
            }
          ];
        };
      };
      # The auth middleware answers 401 on every path it covers, and gatus needs an
      # unauthenticated probe. A longer rule wins over the "/" router above.
      ingresses.multi-scrobbler-health = {
        metadata.namespace = "music";
        spec = {
          ingressClassName = "traefik";
          tls = [{hosts = [host];}];
          rules = [
            {
              inherit host;
              http.paths = [
                {
                  path = "/healthz";
                  pathType = "Exact";
                  backend.service = {
                    name = "multi-scrobbler";
                    port.number = 9078;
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
