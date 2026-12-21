_: {
  flake.k8sModules.gotify = {config, ...}: let
    host = "gotify.${config.homelab.zone.ext}";
    idp = "https://id.${config.homelab.zone.ext}";
  in {
    kubernetes.resources = {
      persistentVolumeClaims.gotify-data = {
        metadata.namespace = "monitoring";
        metadata.annotations."k8up.io/backup" = "true";
        spec = {
          accessModes = ["ReadWriteOnce"];
          storageClassName = "local-path";
          resources.requests.storage = "1Gi";
        };
      };

      onePasswordItems.gotify = {
        metadata.namespace = "monitoring";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/55jzhuryogagtntvhctcs5gh4y";
      };

      deployments.gotify = {
        metadata.namespace = "monitoring";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "gotify";
          template = {
            metadata.labels.app = "gotify";
            spec = {
              automountServiceAccountToken = false;
              securityContext = {
                runAsNonRoot = true;
                runAsUser = 65532;
                runAsGroup = 65532;
                fsGroup = 65532;
                seccompProfile.type = "RuntimeDefault";
              };
              containers.gotify = {
                image = "docker.io/gotify/server:3.2.0@sha256:0d136716127ca81f2ffd451b9aaf98c3e9e335e50c0c16d5a49180b5a40468eb";
                # The operator mints the client credentials; the admin password comes from 1Password.
                env = [
                  {
                    # Unprivileged port; the Service publishes 80.
                    name = "GOTIFY_SERVER_PORT";
                    value = "8080";
                  }
                  {
                    name = "GOTIFY_SERVER_SECURECOOKIE";
                    value = "true";
                  }
                  {
                    name = "GOTIFY_DATABASE_DIALECT";
                    value = "sqlite3";
                  }
                  {
                    name = "GOTIFY_DATABASE_CONNECTION";
                    value = "/app/data/gotify.db";
                  }
                  {
                    name = "GOTIFY_UPLOADEDIMAGESDIR";
                    value = "/app/data/images/";
                  }
                  {
                    name = "GOTIFY_PLUGINSDIR";
                    value = "/app/data/plugins/";
                  }
                  {
                    # Local auth stays on: the reconciler uses HTTP Basic auth.
                    name = "GOTIFY_LOCALAUTH_ENABLED";
                    value = "true";
                  }
                  {
                    name = "GOTIFY_OIDC_ENABLED";
                    value = "true";
                  }
                  {
                    name = "GOTIFY_OIDC_ISSUER";
                    value = idp;
                  }
                  {
                    name = "GOTIFY_OIDC_CLIENTID";
                    valueFrom.secretKeyRef = {
                      name = "gotify-oidc-credentials";
                      key = "client_id";
                    };
                  }
                  {
                    name = "GOTIFY_OIDC_CLIENTSECRET";
                    valueFrom.secretKeyRef = {
                      name = "gotify-oidc-credentials";
                      key = "client_secret";
                    };
                  }
                  {
                    name = "GOTIFY_DEFAULTUSER_PASS";
                    valueFrom.secretKeyRef = {
                      name = "gotify";
                      key = "GOTIFY_DEFAULTUSER_PASS";
                    };
                  }
                  {
                    name = "GOTIFY_OIDC_REDIRECTURL";
                    value = "https://${host}/auth/oidc/callback";
                  }
                  {
                    name = "GOTIFY_OIDC_AUTOREGISTER";
                    value = "true";
                  }
                  {
                    name = "GOTIFY_OIDC_LINK_BY_USERNAME";
                    value = "true";
                  }
                  {
                    name = "GOTIFY_OIDC_USERNAMECLAIM";
                    value = "preferred_username";
                  }
                  {
                    name = "GOTIFY_OIDC_GROUPS_CLAIM";
                    value = "groups";
                  }
                  {
                    name = "GOTIFY_OIDC_GROUPS_ADMIN";
                    value = "admin";
                  }
                  {
                    name = "GOTIFY_OIDC_SCOPES";
                    value = "openid,profile,email,groups";
                  }
                  {
                    name = "GOTIFY_OIDC_AUTO_REDIRECT";
                    value = "true";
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
                  path = "/health";
                  port = 8080;
                };
                livenessProbe.httpGet = {
                  path = "/health";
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
                  persistentVolumeClaim.claimName = "gotify-data";
                }
              ];
            };
          };
        };
      };

      services.gotify = {
        metadata.namespace = "monitoring";
        spec = {
          selector.app = "gotify";
          ports.http = {
            port = 80;
            targetPort = 8080;
          };
        };
      };

      ingresses.gotify = {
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
                    name = "gotify-anubis";
                    port.number = 8080;
                  };
                }
              ];
            }
          ];
        };
      };

      pocketIDOIDCClients.gotify = {
        metadata.namespace = "monitoring";
        spec = {
          name = "Gotify";
          notes = "Push notifications";
          callbackUrls = [
            "https://${host}/auth/oidc/callback"
            "gotify://oidc/callback"
          ];
        };
      };
    };
  };
}
