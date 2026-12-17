_: {
  flake.k8sModules.aurral = {config, ...}: let
    host = "aurral.${config.homelab.zone.int}";
    idp = "https://id.${config.homelab.zone.ext}";
  in {
    kubernetes.resources = {
      onePasswordItems.aurral = {
        metadata.namespace = "music";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/ejzg42hccfbt6z7st3cfu6ewiu";
      };

      pocketIDOIDCClients.aurral = {
        metadata.namespace = "music";
        spec = {
          name = "Aurral";
          callbackUrls = ["https://${host}/sso/callback"];
        };
      };

      deployments.aurral = {
        metadata.namespace = "music";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "aurral";
          template = {
            metadata.labels.app = "aurral";
            spec = {
              automountServiceAccountToken = false;
              securityContext.seccompProfile.type = "RuntimeDefault";
              containers.aurral = {
                image = "ghcr.io/lklynet/aurral:latest@sha256:56e116d4b82d47b938ba0abdcc8af90cf66a9fe1e798d78edf46a4add847aed1";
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
                    name = "TRUST_PROXY";
                    value = "true";
                  }
                  {
                    name = "AURRAL_PUBLIC_URL";
                    value = "https://${host}";
                  }
                  {
                    name = "LIBRARY_FOLDER";
                    value = "/music";
                  }
                  {
                    name = "FILE_BROWSE_ROOTS";
                    value = "/music";
                  }
                  {
                    name = "PATH_MAPPINGS";
                    value = "/app/downloads|/downloads;tidarr|/downloads|/tidarr-downloads";
                  }
                  {
                    name = "OIDC_ENABLED";
                    value = "true";
                  }
                  {
                    name = "OIDC_ISSUER";
                    value = idp;
                  }
                  {
                    name = "OIDC_CLIENT_ID";
                    valueFrom.secretKeyRef = {
                      name = "aurral-oidc-credentials";
                      key = "client_id";
                    };
                  }
                  {
                    name = "OIDC_CLIENT_SECRET";
                    valueFrom.secretKeyRef = {
                      name = "aurral-oidc-credentials";
                      key = "client_secret";
                    };
                  }
                  {
                    name = "OIDC_REDIRECT_URI";
                    value = "https://${host}/sso/callback";
                  }
                  {
                    name = "OIDC_DOMAIN";
                    value = idp;
                  }
                ];
                ports.http.containerPort = 3001;
                volumeMounts = [
                  {
                    name = "config";
                    mountPath = "/config";
                  }
                  {
                    name = "music";
                    mountPath = "/music";
                  }
                  {
                    name = "downloads";
                    mountPath = "/downloads";
                  }
                  {
                    name = "tidarr-downloads";
                    mountPath = "/tidarr-downloads";
                    readOnly = true;
                  }
                  {
                    name = "inbox";
                    mountPath = "/inbox";
                  }
                  {
                    name = "cookies";
                    mountPath = "/cookies.txt";
                    subPath = "YTDLP_COOKIES";
                    readOnly = true;
                  }
                  {
                    name = "tmp";
                    mountPath = "/tmp";
                  }
                ];
                securityContext.readOnlyRootFilesystem = true;
                readinessProbe.tcpSocket.port = 3001;
                livenessProbe.tcpSocket.port = 3001;
                livenessProbe.initialDelaySeconds = 30;
                # Aurral starts one process per task, each with its own heap of up to
                # 512 MB, so the 340 MB idle baseline is not the peak.
                resources = {
                  requests = {
                    cpu = "20m";
                    memory = "384Mi";
                  };
                  limits = {
                    cpu = "2";
                    memory = "1Gi";
                  };
                };
              };
              volumes = [
                {
                  name = "config";
                  hostPath = {
                    path = "/media/data/aurral/config";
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
                {
                  name = "downloads";
                  hostPath = {
                    path = "/home/daniel/slskd-downloads";
                    type = "DirectoryOrCreate";
                  };
                }
                {
                  name = "tidarr-downloads";
                  hostPath = {
                    path = "/media/data/tidarr/config/nzb_downloads";
                    type = "DirectoryOrCreate";
                  };
                }
                {
                  name = "inbox";
                  hostPath = {
                    path = "/home/daniel/music-inbox";
                    type = "DirectoryOrCreate";
                  };
                }
                {
                  name = "cookies";
                  secret.secretName = "aurral";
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

      services.aurral = {
        metadata.namespace = "music";
        spec = {
          selector.app = "aurral";
          ports.http = {
            port = 3001;
            targetPort = 3001;
          };
        };
      };

      ingresses.aurral = {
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
                    name = "aurral";
                    port.number = 3001;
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
