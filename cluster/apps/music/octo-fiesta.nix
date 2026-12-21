_: {
  flake.k8sModules.octo-fiesta = {config, ...}: let
    host = "octo-fiesta.${config.homelab.zone.int}";
  in {
    kubernetes.resources = {
      onePasswordItems.octo-fiesta = {
        metadata.namespace = "music";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/dqkdjnr723pxtuju3g22hnug3i";
      };

      deployments.octo-fiesta = {
        metadata.namespace = "music";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "octo-fiesta";
          template = {
            metadata.labels.app = "octo-fiesta";
            spec = {
              automountServiceAccountToken = false;
              securityContext = {
                runAsNonRoot = true;
                runAsUser = 65532;
                runAsGroup = 65532;
                fsGroup = 65532;
                seccompProfile.type = "RuntimeDefault";
              };
              containers.octo-fiesta = {
                image = "ghcr.io/v1ck3s/octo-fiesta:v0.12@sha256:40b6b55f1a7d7949edf2d0fe3dfa66c9ec923b18172b817a4447bc5c80eef01e";
                env = [
                  {
                    name = "TZ";
                    value = "Europe/Berlin";
                  }
                  {
                    name = "HOME";
                    value = "/tmp";
                  }
                  {
                    name = "ASPNETCORE_ENVIRONMENT";
                    value = "Production";
                  }
                  {
                    name = "ASPNETCORE_URLS";
                    value = "http://+:8080";
                  }
                  {
                    name = "Library__DownloadPath";
                    value = "/tmp/downloads";
                  }
                  {
                    name = "Subsonic__Url";
                    value = "http://aurral.music.svc.cluster.local:3001";
                  }
                  {
                    name = "Subsonic__MusicService";
                    value = "Tidal";
                  }
                  {
                    # Cache keeps tracks out of the library; nothing is mounted there.
                    name = "Subsonic__StorageMode";
                    value = "Cache";
                  }
                  {
                    name = "Subsonic__CacheDurationHours";
                    value = "1";
                  }
                  {
                    name = "Subsonic__DownloadMode";
                    value = "Track";
                  }
                  {
                    name = "Subsonic__DisableLibraryScan";
                    value = "true";
                  }
                  {
                    name = "Subsonic__StreamWhileDownloading";
                    value = "true";
                  }
                  {
                    name = "Tidal__TokenStore";
                    value = "/tmp/tidal-tokens.json";
                  }
                  {
                    name = "Tidal__RefreshToken";
                    valueFrom.secretKeyRef = {
                      name = "octo-fiesta";
                      key = "TIDAL_REFRESH_TOKEN";
                    };
                  }
                ];
                ports.http.containerPort = 8080;
                volumeMounts = [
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
                  port = 8080;
                };
                livenessProbe.httpGet = {
                  path = "/";
                  port = 8080;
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
              volumes = [
                {
                  name = "tmp";
                  emptyDir = {};
                }
              ];
            };
          };
        };
      };

      services.octo-fiesta = {
        metadata.namespace = "music";
        spec = {
          selector.app = "octo-fiesta";
          ports.http = {
            port = 8080;
            targetPort = 8080;
          };
        };
      };

      ingresses.octo-fiesta = {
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
                    name = "octo-fiesta";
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
