{lib, ...}: let
  gluetun = import ./_gluetun.nix;
in {
  flake.k8sModules.tidarr = {config, ...}: let
    host = "tidarr.${config.homelab.zone.int}";
  in {
    kubernetes.resources = {
      deployments.tidarr = {
        metadata.namespace = "music";
        spec = {
          replicas = 1;
          selector.matchLabels.app = "tidarr";
          template = {
            metadata.labels.app = "tidarr";
            spec = {
              automountServiceAccountToken = false;
              securityContext.seccompProfile.type = "RuntimeDefault";
              containers =
                lib.optionalAttrs gluetun.enable {
                  gluetun = gluetun.container {
                    port = 8484;
                  };
                }
                // {
                  tidarr = {
                    image = "docker.io/cstaelen/tidarr:latest@sha256:3170fafc7078040d5475f38a83e9e7e81ad58b8f42902e4bdd68cad9f3add245";
                    env = [
                      {
                        name = "TZ";
                        value = "Europe/Berlin";
                      }
                      {
                        name = "PUID";
                        value = "1000";
                      }
                      {
                        name = "PGID";
                        value = "100";
                      }
                      {
                        # tidarr pushes to Gotify itself; the token comes from the
                        # app the provisioner mints.
                        name = "GOTIFY_URL";
                        value = "http://gotify.monitoring.svc.cluster.local";
                      }
                      {
                        name = "GOTIFY_TOKEN";
                        valueFrom.secretKeyRef = {
                          name = "gotify-app-tokens";
                          key = "tidarr";
                          optional = true;
                        };
                      }
                      {
                        # /shared is a hostPath: a half-installed pnpm there poisons every start.
                        name = "COREPACK_HOME";
                        value = "/tmp/corepack";
                      }
                    ];
                    ports.http.containerPort = 8484;
                    securityContext.readOnlyRootFilesystem = true;
                    volumeMounts = [
                      {
                        name = "config";
                        mountPath = "/shared";
                      }
                      {
                        name = "music";
                        mountPath = "/music";
                      }
                      {
                        name = "corepack";
                        mountPath = "/tmp";
                      }
                    ];
                    readinessProbe.httpGet = {
                      path = "/";
                      port = 8484;
                    };
                    livenessProbe.httpGet = {
                      path = "/";
                      port = 8484;
                    };
                    livenessProbe.initialDelaySeconds = 30;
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
                };

              volumes =
                [
                  {
                    name = "config";
                    hostPath = {
                      path = "/media/data/tidarr/config";
                      type = "DirectoryOrCreate";
                    };
                  }
                  {
                    name = "music";
                    hostPath = {
                      path = "/media/data/music";
                      type = "DirectoryOrCreate";
                    };
                  }
                ]
                ++ lib.optional gluetun.enable gluetun.volume
                ++ [
                  {
                    name = "corepack";
                    emptyDir = {};
                  }
                ];
            };
          };
        };
      };

      services.tidarr = {
        metadata.namespace = "music";
        spec = {
          selector.app = "tidarr";
          ports.http = {
            port = 8484;
            targetPort = 8484;
          };
        };
      };

      ingresses.tidarr = {
        metadata.namespace = "music";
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
                    name = "tidarr";
                    port.number = 8484;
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
