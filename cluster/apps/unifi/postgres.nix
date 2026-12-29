_: {
  flake.k8sModules.unifi = _: {
    kubernetes.resources = {
      namespaces.unifi = {};

      # PostgreSQL trusts every connection from the cluster, so it must not be
      # reachable from outside this namespace.
      networkPolicies.unifi-postgres = {
        metadata.namespace = "unifi";
        spec = {
          podSelector.matchLabels.app = "unifi-postgres";
          policyTypes = ["Ingress"];
          ingress = [
            {
              # The whole namespace: every UniFi service connects to this server.
              from = [
                {
                  namespaceSelector.matchLabels."kubernetes.io/metadata.name" = "unifi";
                }
              ];
              ports = [{port = 5432;}];
            }
          ];
        };
      };

      # UniFi needs a role and a database per service. PostgreSQL trusts the pod,
      # so the roles carry no password. Version 14 is a ceiling: ulp-go sends SQL
      # that 15 and newer reject, which breaks login.
      configMaps.unifi-postgres-init = {
        metadata.namespace = "unifi";
        data."10-roles.sql" = builtins.concatStringsSep "\n" (
          map (role: "CREATE ROLE \"${role}\" LOGIN CREATEDB;") [
            "unifi-core"
            "ulp-go"
            "uid"
            "unifi-credential-server"
            "unifi-directory"
            "ucs-agent"
            "ucs-update"
            "unifi-identity-update"
            "unifi-network"
          ]
          ++ map (db: "CREATE DATABASE \"${db.name}\" OWNER \"${db.owner}\";") [
            {
              name = "unifi-core";
              owner = "unifi-core";
            }
            {
              name = "ulp-go";
              owner = "ulp-go";
            }
            {
              name = "uid";
              owner = "uid";
            }
            {
              name = "unifi-credential-server";
              owner = "unifi-credential-server";
            }
            {
              name = "ucs-user-assets";
              owner = "unifi-credential-server";
            }
            {
              name = "unifi-directory";
              owner = "unifi-directory";
            }
            {
              name = "ucs-agent";
              owner = "ucs-agent";
            }
            {
              name = "unifi-identity-update";
              owner = "ucs-update";
            }
            {
              name = "unifi-network";
              owner = "unifi-network";
            }
          ]
        );
      };

      persistentVolumeClaims.unifi-postgres-data = {
        metadata.namespace = "unifi";
        metadata.annotations."k8up.io/backup" = "true";
        spec = {
          accessModes = ["ReadWriteOnce"];
          storageClassName = "local-path";
          resources.requests.storage = "2Gi";
        };
      };

      services.unifi-postgres = {
        metadata.namespace = "unifi";
        spec = {
          selector.app = "unifi-postgres";
          ports.postgres = {
            port = 5432;
            targetPort = 5432;
          };
        };
      };

      deployments.unifi-postgres = {
        metadata.namespace = "unifi";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "unifi-postgres";
          template = {
            metadata.labels.app = "unifi-postgres";
            spec = {
              automountServiceAccountToken = false;
              securityContext = {
                runAsNonRoot = true;
                runAsUser = 999;
                runAsGroup = 999;
                fsGroup = 999;
                seccompProfile.type = "RuntimeDefault";
              };
              containers.postgres = {
                image = "docker.io/library/postgres:14@sha256:c0e9c0e9bac7e4c1834b698217a03ee5c708de30d313c84a506972de0e24b059";
                env = [
                  {
                    name = "POSTGRES_USER";
                    value = "postgres";
                  }
                  {
                    # The UniFi apps connect as password-less roles.
                    name = "POSTGRES_HOST_AUTH_METHOD";
                    value = "trust";
                  }
                  {
                    name = "PGDATA";
                    value = "/var/lib/postgresql/data/pgdata";
                  }
                ];
                ports.postgres.containerPort = 5432;
                volumeMounts = [
                  {
                    name = "data";
                    mountPath = "/var/lib/postgresql/data";
                  }
                  {
                    name = "init";
                    mountPath = "/docker-entrypoint-initdb.d";
                    readOnly = true;
                  }
                  {
                    name = "run";
                    mountPath = "/var/run/postgresql";
                  }
                  {
                    name = "tmp";
                    mountPath = "/tmp";
                  }
                ];
                readinessProbe.exec.command = ["pg_isready" "-U" "postgres"];
                livenessProbe.exec.command = ["pg_isready" "-U" "postgres"];
                livenessProbe.initialDelaySeconds = 30;
                securityContext = {
                  allowPrivilegeEscalation = false;
                  readOnlyRootFilesystem = true;
                  capabilities.drop = ["ALL"];
                };
                resources = {
                  requests = {
                    cpu = "50m";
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
                  name = "data";
                  persistentVolumeClaim.claimName = "unifi-postgres-data";
                }
                {
                  name = "init";
                  configMap.name = "unifi-postgres-init";
                }
                {
                  name = "run";
                  emptyDir = {};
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
    };
  };
}
