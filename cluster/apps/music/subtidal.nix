_: {
  flake.k8sModules.subtidal = {config, ...}: let
    host = "subtidal.${config.homelab.zone.int}";
  in {
    kubernetes.resources = {
      onePasswordItems.subtidal = {
        metadata.namespace = "music";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/jwvtr3fjheak6qnwxef3qca5eu";
      };

      deployments.subtidal = {
        metadata.namespace = "music";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "subtidal";
          template = {
            metadata.labels.app = "subtidal";
            spec = {
              automountServiceAccountToken = false;
              securityContext = {
                # The old podman unit wrote tokens.json as 986; keep that owner.
                runAsUser = 986;
                runAsGroup = 986;
                seccompProfile.type = "RuntimeDefault";
              };
              initContainers.prepare = {
                image = "docker.io/library/busybox:1.38@sha256:2d0d9169fc0a3269ef05f24de738404f8dea709fa115a63d6c24190d6a452082";
                # hostPath directories arrive as root, so the pod cannot write them.
                command = ["sh" "-c" "chown -R 986:986 /data"];
                volumeMounts = [
                  {
                    name = "data";
                    mountPath = "/data";
                  }
                ];
                securityContext = {
                  runAsUser = 0;
                  allowPrivilegeEscalation = false;
                  readOnlyRootFilesystem = true;
                  capabilities = {
                    drop = ["ALL"];
                    add = ["CHOWN"];
                  };
                };
                resources = {
                  requests = {
                    cpu = "5m";
                    memory = "16Mi";
                  };
                  limits = {
                    cpu = "100m";
                    memory = "32Mi";
                  };
                };
              };
              containers.subtidal = {
                image = "ghcr.io/frostplexx/subtidal:latest@sha256:bdf708c51454b425b22cf39737babce2613febe2980a311c531401e4189e7e9a";
                env = [
                  {
                    name = "TZ";
                    value = "Europe/Berlin";
                  }
                  {
                    name = "XDG_CONFIG_HOME";
                    value = "/config";
                  }
                  {
                    name = "SUBTIDAL_TOKEN_FILE";
                    value = "/data/tokens.json";
                  }
                  {
                    name = "RUST_LOG";
                    value = "info";
                  }
                ];
                ports.http.containerPort = 8000;
                volumeMounts = [
                  {
                    name = "data";
                    mountPath = "/data";
                  }
                  {
                    name = "settings";
                    mountPath = "/config/subtidal/settings.toml";
                    subPath = "SETTINGS_TOML";
                    readOnly = true;
                  }
                ];
                # Subsonic clients authenticate themselves, so no forward auth.
                readinessProbe.exec.command = [
                  "curl"
                  "-fsS"
                  "http://127.0.0.1:8000/rest/ping"
                ];
                livenessProbe.exec.command = [
                  "curl"
                  "-fsS"
                  "http://127.0.0.1:8000/rest/ping"
                ];
                livenessProbe.initialDelaySeconds = 10;
                securityContext = {
                  allowPrivilegeEscalation = false;
                  readOnlyRootFilesystem = true;
                  capabilities.drop = ["ALL"];
                };
                resources = {
                  requests = {
                    cpu = "10m";
                    memory = "32Mi";
                  };
                  limits = {
                    cpu = "200m";
                    memory = "128Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "data";
                  hostPath = {
                    path = "/var/lib/subtidal";
                    type = "DirectoryOrCreate";
                  };
                }
                {
                  name = "settings";
                  secret.secretName = "subtidal";
                }
              ];
            };
          };
        };
      };

      services.subtidal = {
        metadata.namespace = "music";
        spec = {
          selector.app = "subtidal";
          ports.http = {
            port = 8000;
            targetPort = 8000;
          };
        };
      };

      ingresses.subtidal = {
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
                    name = "subtidal";
                    port.number = 8000;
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
