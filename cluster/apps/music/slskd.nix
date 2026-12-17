{lib, ...}: let
  gluetun = import ./_gluetun.nix;
in {
  flake.k8sModules.slskd = {config, ...}: let
    host = "slskd.${config.homelab.zone.int}";
  in {
    kubernetes.resources = {
      onePasswordItems.slskd = {
        metadata.namespace = "music";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/jscsa6u6oafdrokxjgxbkhojei";
      };

      deployments.slskd = {
        metadata.namespace = "music";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "slskd";
          template = {
            metadata.labels.app = "slskd";
            spec = {
              automountServiceAccountToken = false;
              securityContext.seccompProfile.type = "RuntimeDefault";
              containers =
                lib.optionalAttrs gluetun.enable {
                  gluetun = gluetun.container {
                    port = 5030;
                    vpnPort = 47594;
                  };
                }
                // {
                  slskd = {
                    image = "docker.io/slskd/slskd:latest@sha256:d0963a3e5b16facd295bf4f2156dad0182f246b1b21a032cae12f5494c694843";
                    env = [
                      {
                        name = "TZ";
                        value = "Europe/Berlin";
                      }
                      {
                        # Every setting lives in slskd.yml; the UI writes it back there.
                        name = "SLSKD_REMOTE_CONFIGURATION";
                        value = "true";
                      }
                    ];
                    ports.http.containerPort = 5030;
                    securityContext.readOnlyRootFilesystem = true;
                    volumeMounts = [
                      {
                        name = "app";
                        mountPath = "/app";
                      }
                      {
                        name = "downloads";
                        mountPath = "/app/downloads";
                      }
                      {
                        name = "config";
                        mountPath = "/app/slskd.yml";
                        subPath = "SLSKD_YML";
                        readOnly = true;
                      }
                      {
                        name = "tmp";
                        mountPath = "/tmp";
                      }
                      {
                        name = "dotnet";
                        mountPath = "/.net";
                      }
                    ];
                    readinessProbe.httpGet = {
                      path = "/";
                      port = 5030;
                    };
                    livenessProbe.httpGet = {
                      path = "/";
                      port = 5030;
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
                    name = "app";
                    hostPath = {
                      path = "/var/lib/slskd";
                      type = "DirectoryOrCreate";
                    };
                  }
                  {
                    name = "downloads";
                    hostPath = {
                      path = "/home/daniel/slskd-downloads";
                      type = "DirectoryOrCreate";
                    };
                  }
                  {
                    name = "config";
                    secret.secretName = "slskd";
                  }
                  {
                    name = "tmp";
                    emptyDir = {};
                  }
                  {
                    name = "dotnet";
                    emptyDir = {};
                  }
                ]
                ++ lib.optional gluetun.enable gluetun.volume;
            };
          };
        };
      };

      services.slskd = {
        metadata.namespace = "music";
        spec = {
          selector.app = "slskd";
          ports.http = {
            port = 5030;
            targetPort = 5030;
          };
        };
      };

      ingresses.slskd = {
        metadata = {
          namespace = "music";
          annotations."traefik.ingress.kubernetes.io/router.middlewares" = "slskd-auth@file";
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
                    name = "slskd";
                    port.number = 5030;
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
