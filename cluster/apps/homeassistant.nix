_: let
  configuration = {
    host,
    idp,
  }:
    /*
    yaml
    */
    ''
      default_config:

      automation: !include automations.yaml
      script: !include scripts.yaml
      scene: !include scenes.yaml

      homeassistant:
        external_url: "https://${host}"
        internal_url: "https://${host}"

      # auth_oidc is a custom component; it needs /config/custom_components/auth_oidc.
      auth_oidc:
        client_id: !secret auth_oidc_client_id
        client_secret: !secret auth_oidc_client_secret
        discovery_url: ${idp}/.well-known/openid-configuration
        display_name: Pocket ID
        roles:
          admin: admin

      # Wake-on-LAN for the gaming PC. The switch turns it on with a magic packet
      # and off over SSH; the key on the host carries a forced poweroff command.
      switch:
        - platform: wake_on_lan
          name: tiramisu
          mac: "74:56:3c:30:fc:b7"
          # State comes from a ping. The DHCP reservation fixes the address; no DNS name exists.
          host: 192.168.0.5
          broadcast_address: "192.168.0.255"
          broadcast_port: 9
          turn_off:
            service: shell_command.tiramisu_poweroff

      shell_command:
        tiramisu_poweroff: >-
          ssh -i /secrets/wol/id_ed25519 -o IdentitiesOnly=yes
          -o StrictHostKeyChecking=accept-new -o ConnectTimeout=5
          power@192.168.0.5 poweroff

      rest_command:
        aurral_get:
          url: "{{ url }}"
          method: GET
          headers:
            X-Api-Key: !secret aurral_api_key
            Accept: "application/json"
          timeout: 30

        aurral_post:
          url: "{{ url }}"
          method: POST
          headers:
            X-Api-Key: !secret aurral_api_key
            Accept: "application/json"
          content_type: "application/json"
          payload: "{{ payload }}"
          timeout: 30
    '';
in {
  flake.k8sModules.homeassistant = {config, ...}: let
    host = "has.${config.homelab.zone.int}";
    idp = "https://id.${config.homelab.zone.ext}";
  in {
    kubernetes.resources = {
      namespaces.homeassistant = {};

      persistentVolumeClaims.homeassistant-config = {
        metadata.namespace = "homeassistant";
        metadata.annotations."k8up.io/backup" = "true";
        spec = {
          accessModes = ["ReadWriteOnce"];
          storageClassName = "local-path";
          resources.requests.storage = "5Gi";
        };
      };

      # Private key for the poweroff user on tiramisu.
      onePasswordItems.wol-ssh = {
        metadata.namespace = "homeassistant";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/qa6meuj2aag2tuk5wt3owcfzhq";
      };

      onePasswordItems.homeassistant = {
        metadata.namespace = "homeassistant";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/edadkym4xkgaxx57ur6rzy4izi";
      };

      pocketIDOIDCClients.homeassistant = {
        metadata.namespace = "homeassistant";
        spec = {
          name = "Home Assistant";
          callbackUrls = ["https://${host}/auth/oidc/callback"];
        };
      };

      configMaps.homeassistant-config = {
        metadata.namespace = "homeassistant";
        data = {
          "configuration.yaml" = configuration {inherit host idp;};
          "automations.yaml" = "[]";
          "scripts.yaml" = "{}";
          "scenes.yaml" = "[]";
        };
      };

      # HA persists the effective http config here and stages changes as "pending"
      # until someone confirms in the UI; a restore brings its own copy back and
      # Core then restarts every five minutes. Pinning it keeps both in step.
      # A separate ConfigMap: ".storage/http" is not a legal ConfigMap key.
      configMaps.homeassistant-http-store = {
        metadata.namespace = "homeassistant";
        data.http = builtins.toJSON {
          version = 3;
          minor_version = 1;
          key = "http";
          data = {
            stable = {
              server_port = 8123;
              use_x_forwarded_for = true;
              trusted_proxies = ["10.42.0.0/16" "192.168.139.0/24"];
              cors_allowed_origins = ["https://cast.home-assistant.io"];
              login_attempts_threshold = -1;
              ip_ban_enabled = true;
              ssl_profile = "intermediate_v6";
              use_x_frame_options = true;
            };
            pending = null;
            yaml_migration_done = true;
          };
        };
      };

      deployments.homeassistant = {
        metadata.namespace = "homeassistant";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "homeassistant";
          template = {
            metadata.labels.app = "homeassistant";
            spec = {
              # Discovery (mDNS, SSDP) needs the node network; the Service still routes 8123.
              hostNetwork = true;
              dnsPolicy = "ClusterFirstWithHostNet";
              automountServiceAccountToken = false;
              securityContext.seccompProfile.type = "RuntimeDefault";
              initContainers.secrets = {
                image = "docker.io/library/busybox:1.38@sha256:850f8d5ddea5167d5818f023fbbf809d9dcffc9d3c844e597e26b27b401ab7d5";
                command = ["/bin/sh" "-c"];
                args = [
                  # HA clears /config on restore, so nothing may be mounted inside it.
                  # Config from git is copied onto the PVC here instead.
                  ''
                    set -eu
                    mkdir -p /config/.storage
                    if [ -f /config/configuration.yaml ] && [ ! -f /config/configuration.yaml.precutover ]; then
                      cp /config/configuration.yaml /config/configuration.yaml.precutover
                    fi
                    cp /src/config/configuration.yaml /config/configuration.yaml
                    for f in automations.yaml scripts.yaml scenes.yaml; do
                      [ -e "/config/$f" ] || cp "/src/config/$f" "/config/$f"
                    done
                    cp /src/http/http /config/.storage/http
                    touch /config/secrets.yaml
                    for key in auth_oidc_client_id auth_oidc_client_secret aurral_api_key; do
                      sed -i "/^$key:/d" /config/secrets.yaml
                    done
                    printf 'auth_oidc_client_id: %s\nauth_oidc_client_secret: %s\naurral_api_key: %s\n' \
                      "$OIDC_CLIENT_ID" "$OIDC_CLIENT_SECRET" "$AURRAL_API_KEY" >> /config/secrets.yaml
                    chmod 600 /config/secrets.yaml
                  ''
                ];
                env = [
                  {
                    name = "OIDC_CLIENT_ID";
                    valueFrom.secretKeyRef = {
                      name = "homeassistant-oidc-credentials";
                      key = "client_id";
                    };
                  }
                  {
                    name = "OIDC_CLIENT_SECRET";
                    valueFrom.secretKeyRef = {
                      name = "homeassistant-oidc-credentials";
                      key = "client_secret";
                    };
                  }
                  {
                    name = "AURRAL_API_KEY";
                    valueFrom.secretKeyRef = {
                      name = "homeassistant";
                      key = "AURRAL_API_KEY";
                    };
                  }
                ];
                volumeMounts = [
                  {
                    name = "config";
                    mountPath = "/config";
                  }
                  {
                    name = "configuration";
                    mountPath = "/src/config";
                    readOnly = true;
                  }
                  {
                    name = "http-store";
                    mountPath = "/src/http";
                    readOnly = true;
                  }
                  {
                    name = "wol";
                    mountPath = "/secrets/wol";
                    readOnly = true;
                  }
                ];
                securityContext = {
                  runAsUser = 0;
                  runAsGroup = 0;
                  allowPrivilegeEscalation = false;
                  readOnlyRootFilesystem = true;
                  capabilities.drop = ["ALL"];
                };
                resources = {
                  requests = {
                    cpu = "10m";
                    memory = "16Mi";
                  };
                  limits.memory = "32Mi";
                };
              };
              containers.homeassistant = {
                image = "ghcr.io/home-assistant/home-assistant:stable@sha256:03c0f60f78b6957be16883a996aca11ba3b8bb9cdde4110e6f926a85cdcb2c6d";
                env = [
                  {
                    name = "TZ";
                    value = "Europe/Berlin";
                  }
                ];
                ports.http.containerPort = 8123;
                volumeMounts = [
                  {
                    name = "config";
                    mountPath = "/config";
                  }
                  {
                    name = "dbus";
                    mountPath = "/run/dbus";
                    readOnly = true;
                  }
                ];
                # Home Assistant takes minutes to boot, mostly downloading integrations.
                startupProbe = {
                  httpGet = {
                    path = "/";
                    port = 8123;
                  };
                  periodSeconds = 10;
                  failureThreshold = 90;
                };
                readinessProbe.httpGet = {
                  path = "/";
                  port = 8123;
                };
                livenessProbe = {
                  httpGet = {
                    path = "/";
                    port = 8123;
                  };
                  initialDelaySeconds = 60;
                  failureThreshold = 6;
                  periodSeconds = 30;
                };
                securityContext = {
                  runAsUser = 0;
                  runAsGroup = 0;
                  allowPrivilegeEscalation = false;
                  capabilities = {
                    add = ["SYS_ADMIN" "NET_ADMIN" "NET_RAW" "DAC_READ_SEARCH"];
                    drop = ["ALL"];
                  };
                };
                resources = {
                  requests = {
                    cpu = "100m";
                    memory = "1Gi";
                  };
                  limits = {
                    cpu = "2";
                    memory = "2Gi";
                  };
                };
              };
              volumes = [
                {
                  name = "config";
                  persistentVolumeClaim.claimName = "homeassistant-config";
                }
                {
                  name = "configuration";
                  configMap.name = "homeassistant-config";
                }
                {
                  name = "http-store";
                  configMap = {
                    name = "homeassistant-http-store";
                    items = [
                      {
                        key = "http";
                        path = "http";
                      }
                    ];
                  };
                }
                {
                  name = "dbus";
                  hostPath.path = "/run/dbus";
                }
                {
                  # ssh refuses a key that others can read.
                  name = "wol";
                  secret = {
                    secretName = "wol-ssh";
                    defaultMode = 256;
                  };
                }
              ];
            };
          };
        };
      };

      services.homeassistant = {
        metadata.namespace = "homeassistant";
        spec = {
          selector.app = "homeassistant";
          ports.http = {
            port = 8123;
            targetPort = 8123;
          };
        };
      };

      ingresses.homeassistant = {
        metadata.namespace = "homeassistant";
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
                    name = "homeassistant";
                    port.number = 8123;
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
