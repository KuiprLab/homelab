_: {
  flake.k8sModules.traefik = _: {
    kubernetes.resources = {
      namespaces.traefik = {};

      serviceAccounts.traefik.metadata.namespace = "traefik";

      persistentVolumeClaims.traefik-acme = {
        metadata.namespace = "traefik";
        spec = {
          accessModes = ["ReadWriteOnce"];
          storageClassName = "local-path";
          resources.requests.storage = "1Gi";
        };
      };

      onePasswordItems.traefik-acme = {
        metadata.namespace = "traefik";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/q34earjholgto7umyqvwmxh3ze";
      };

      clusterRoles.traefik.rules = [
        {
          apiGroups = [""];
          resources = ["services" "secrets" "nodes" "configmaps"];
          verbs = ["get" "list" "watch"];
        }
        {
          apiGroups = ["discovery.k8s.io"];
          resources = ["endpointslices"];
          verbs = ["get" "list" "watch"];
        }
        {
          # Routes: which Ingress belongs to this controller.
          apiGroups = ["networking.k8s.io"];
          resources = ["ingresses" "ingressclasses"];
          verbs = ["get" "list" "watch"];
        }
        {
          # Writes the node address into `kubectl get ingress`.
          apiGroups = ["networking.k8s.io"];
          resources = ["ingresses/status"];
          verbs = ["update"];
        }
      ];

      clusterRoleBindings.traefik = {
        roleRef = {
          apiGroup = "rbac.authorization.k8s.io";
          kind = "ClusterRole";
          name = "traefik";
        };
        subjects = [
          {
            kind = "ServiceAccount";
            name = "traefik";
            namespace = "traefik";
          }
        ];
      };

      ingressClasses.traefik.spec.controller = "traefik.io/ingress-controller";

      deployments.traefik = {
        metadata.namespace = "traefik";
        spec = {
          replicas = 1;
          selector.matchLabels.app = "traefik";
          template = {
            metadata.labels.app = "traefik";
            spec = {
              serviceAccountName = "traefik";
              securityContext = {
                runAsUser = 65532;
                runAsGroup = 65532;
                runAsNonRoot = true;
                seccompProfile.type = "RuntimeDefault";
              };
              containers.traefik = {
                image = "docker.io/library/traefik:v3.8.0";
                args = [
                  # Unprivileged ports: the Service publishes 80 and 443 on top of them.
                  "--entrypoints.web.address=:8000"
                  "--entrypoints.websecure.address=:8443"
                  # Default readTimeout is 60s and covers the request body; Home
                  # Assistant backup uploads are larger than that.
                  "--entrypoints.websecure.transport.respondingTimeouts.readTimeout=0"
                  "--entrypoints.websecure.transport.respondingTimeouts.idleTimeout=600s"
                  "--entrypoints.web.transport.respondingTimeouts.readTimeout=0"
                  # Redirect by port, not by entrypoint: websecure listens on 8443 in the pod.
                  "--entrypoints.web.http.redirections.entrypoint.to=:443"
                  "--entrypoints.web.http.redirections.entrypoint.scheme=https"
                  "--entrypoints.web.http.redirections.entrypoint.permanent=true"
                  "--entrypoints.websecure.http.tls.certresolver=letsencrypt"
                  "--entrypoints.websecure.http.tls.domains[0].main=dev.kuipr.de"
                  "--entrypoints.websecure.http.tls.domains[0].sans=*.dev.kuipr.de"
                  "--entrypoints.traefik.address=:8080"
                  "--certificatesresolvers.letsencrypt.acme.email=62436912+frostplexx@users.noreply.github.com"
                  "--certificatesresolvers.letsencrypt.acme.storage=/data/acme.json"
                  "--certificatesresolvers.letsencrypt.acme.dnsChallenge.provider=bunny"
                  "--certificatesresolvers.letsencrypt.acme.dnsChallenge.resolvers=1.1.1.1:53,9.9.9.9:53"
                  "--providers.kubernetesingress=true"
                  "--providers.file.directory=/etc/traefik/dynamic"
                  "--providers.file.watch=true"
                  # Forward auth for apps without OIDC; the plugin runs in-process.
                  "--experimental.plugins.traefik-oidc-auth.moduleName=github.com/sevensolutions/traefik-oidc-auth"
                  "--experimental.plugins.traefik-oidc-auth.version=v0.23.0"
                  "--providers.kubernetesingress.ingressclass=traefik"
                  "--providers.kubernetesingress.ingressendpoint.publishedservice=traefik/traefik"
                  "--api.dashboard=false"
                  "--ping=true"
                  "--log.level=INFO"
                  "--accesslog=true"
                  "--global.checknewversion=false"
                  "--global.sendanonymoususage=false"
                ];
                env = [
                  {
                    # DNS-01 through the Bunny API; the wildcard needs no inbound port.
                    name = "BUNNY_API_KEY";
                    valueFrom.secretKeyRef = {
                      name = "traefik-acme";
                      key = "BUNNY_API_KEY";
                    };
                  }
                ];
                ports = {
                  web.containerPort = 8000;
                  websecure.containerPort = 8443;
                  traefik.containerPort = 8080;
                };
                volumeMounts = [
                  {
                    name = "acme";
                    mountPath = "/data";
                  }
                  {
                    name = "dynamic";
                    mountPath = "/etc/traefik/dynamic";
                  }
                  {
                    # Plugins unpack here; the rootfs is read-only.
                    name = "plugins";
                    mountPath = "/plugins-storage";
                  }
                  {
                    name = "slskd-oidc";
                    mountPath = "/secrets/slskd";
                    readOnly = true;
                  }
                  {
                    name = "scrobble-oidc";
                    mountPath = "/secrets/scrobble";
                    readOnly = true;
                  }
                  {
                    name = "koito-oidc";
                    mountPath = "/secrets/koito";
                    readOnly = true;
                  }
                ];
                securityContext = {
                  allowPrivilegeEscalation = false;
                  readOnlyRootFilesystem = true;
                  capabilities.drop = ["ALL"];
                };
                readinessProbe.httpGet = {
                  path = "/ping";
                  port = 8080;
                };
                livenessProbe.httpGet = {
                  path = "/ping";
                  port = 8080;
                };
                resources = {
                  requests = {
                    cpu = "50m";
                    memory = "128Mi";
                  };
                  limits = {
                    cpu = "500m";
                    memory = "256Mi";
                  };
                };
              };
              volumes = [
                {
                  # Let's Encrypt rate-limits duplicates: acme.json must survive restarts.
                  name = "acme";
                  persistentVolumeClaim.claimName = "traefik-acme";
                }
                {
                  name = "dynamic";
                  configMap.name = "traefik-dynamic";
                }
                {
                  name = "plugins";
                  emptyDir = {};
                }
                {
                  name = "slskd-oidc";
                  secret.secretName = "slskd-oidc-credentials";
                }
                {
                  name = "scrobble-oidc";
                  secret.secretName = "scrobble-oidc-credentials";
                }
                {
                  name = "koito-oidc";
                  secret.secretName = "koito-oidc-credentials";
                }
              ];
            };
          };
        };
      };

      services.traefik = {
        metadata.namespace = "traefik";
        spec = {
          type = "LoadBalancer";
          # Keeps the client IP visible to Traefik and to the logs.
          externalTrafficPolicy = "Local";
          selector.app = "traefik";
          ports = {
            http = {
              port = 80;
              targetPort = 8000;
            };
            https = {
              port = 443;
              targetPort = 8443;
            };
          };
        };
      };
    };
  };
}
