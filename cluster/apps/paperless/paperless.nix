_: {
  flake.k8sModules.paperless = {config, ...}: let
    host = "paperless.${config.homelab.zone.int}";
    idp = "https://id.${config.homelab.zone.ext}";
  in {
    kubernetes.resources = {
      namespaces.paperless = {};

      # Two env var names the image reads directly.
      onePasswordItems.paperless = {
        metadata.namespace = "paperless";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/5w3v4jekfhvk3e5kh3cwhyk63i";
      };

      deployments = {
        paperless = {
          metadata.namespace = "paperless";
          spec = {
            replicas = 1;
            strategy.type = "Recreate";
            selector.matchLabels.app = "paperless";
            template = {
              metadata.labels.app = "paperless";
              spec = {
                automountServiceAccountToken = false;
                securityContext.seccompProfile.type = "RuntimeDefault";
                containers.paperless = {
                  image = "ghcr.io/paperless-ngx/paperless-ngx:latest@sha256:8508853b8a0f8394074260957d0be186c8c64f346973b24a7583de4580f306b9";
                  env =
                    [
                      {
                        name = "TZ";
                        value = "Europe/Berlin";
                      }
                      # The image chowns its data dirs to this pair on boot.
                      {
                        name = "USERMAP_UID";
                        value = "315";
                      }
                      {
                        name = "USERMAP_GID";
                        value = "315";
                      }
                      {
                        name = "GRANIAN_HOST";
                        value = "0.0.0.0";
                      }
                      {
                        name = "GRANIAN_PORT";
                        value = "8000";
                      }
                      {
                        name = "GRANIAN_WORKERS";
                        value = "1";
                      }
                      {
                        name = "PAPERLESS_REDIS";
                        value = "redis://paperless-redis:6379";
                      }
                      {
                        name = "PAPERLESS_DATA_DIR";
                        value = "/usr/src/paperless/data";
                      }
                      {
                        name = "PAPERLESS_MEDIA_ROOT";
                        value = "/usr/src/paperless/media";
                      }
                      {
                        name = "PAPERLESS_CONSUMPTION_DIR";
                        value = "/usr/src/paperless/consume";
                      }
                      {
                        name = "PAPERLESS_TIKA_ENABLED";
                        value = "true";
                      }
                      {
                        name = "PAPERLESS_TIKA_ENDPOINT";
                        value = "http://paperless-tika:9998";
                      }
                      {
                        name = "PAPERLESS_GOTENBERG_ENABLED";
                        value = "true";
                      }
                      {
                        name = "PAPERLESS_TIKA_GOTENBERG_ENDPOINT";
                        value = "http://paperless-gotenberg:3000";
                      }
                      {
                        name = "PAPERLESS_OCR_LANGUAGE";
                        value = "deu+eng";
                      }
                      {
                        name = "PAPERLESS_TIME_ZONE";
                        value = "Europe/Berlin";
                      }
                      {
                        name = "PAPERLESS_URL";
                        value = "https://${host}";
                      }
                      {
                        name = "PAPERLESS_PAGINATION";
                        value = "50";
                      }
                      {
                        name = "PAPERLESS_PAGINATION_MAX";
                        value = "100";
                      }
                      {
                        name = "PAPERLESS_PAGINATION_MIN";
                        value = "10";
                      }
                      {
                        name = "PAPERLESS_LOGOUT_REDIRECT_URL";
                        value = "${idp}/logout";
                      }
                      {
                        name = "PAPERLESS_APPS";
                        value = "allauth.socialaccount.providers.openid_connect";
                      }
                      {
                        name = "PAPERLESS_ACCOUNT_DEFAULT_HTTP_PROTOCOL";
                        value = "https";
                      }
                      {
                        name = "PAPERLESS_ACCOUNT_EMAIL_VERIFICATION";
                        value = "none";
                      }
                      {
                        name = "PAPERLESS_SOCIAL_AUTO_SIGNUP";
                        value = "true";
                      }
                      {
                        name = "PAPERLESS_SOCIAL_ACCOUNT_SYNC_SUPERUSER_GROUP";
                        value = "admin";
                      }
                      {
                        name = "PAPERLESS_DISABLE_REGULAR_LOGIN";
                        value = "true";
                      }
                      {
                        name = "PAPERLESS_REDIRECT_LOGIN_TO_SSO";
                        value = "true";
                      }
                      {
                        name = "PAPERLESS_AI_ENABLED";
                        value = "true";
                      }
                      {
                        # No LLM on purpose: ai_suggestions 400s by design.
                        name = "PAPERLESS_AI_LLM_EMBEDDING_BACKEND";
                        value = "ollama";
                      }
                      {
                        # Text-only 270m variant: paperless only embeds text chunks.
                        name = "PAPERLESS_AI_LLM_EMBEDDING_MODEL";
                        value = "embeddinggemma-2:270m";
                      }
                      {
                        name = "PAPERLESS_AI_LLM_EMBEDDING_ENDPOINT";
                        value = "http://paperless-ollama:11434";
                      }
                    ]
                    ++ [
                      {
                        name = "PAPERLESS_SECRET_KEY";
                        valueFrom.secretKeyRef = {
                          name = "paperless";
                          key = "PAPERLESS_SECRET_KEY";
                        };
                      }
                      {
                        name = "PAPERLESS_SOCIALACCOUNT_PROVIDERS";
                        valueFrom.secretKeyRef = {
                          name = "paperless";
                          key = "PAPERLESS_SOCIALACCOUNT_PROVIDERS";
                        };
                      }
                    ];
                  ports.http.containerPort = 8000;
                  volumeMounts = [
                    {
                      name = "data";
                      mountPath = "/usr/src/paperless/data";
                    }
                    {
                      name = "media";
                      mountPath = "/usr/src/paperless/media";
                    }
                    {
                      name = "consume";
                      mountPath = "/usr/src/paperless/consume";
                    }
                  ];
                  # Django derives ALLOWED_HOSTS from PAPERLESS_URL and 400s on any other Host.
                  readinessProbe.httpGet = {
                    path = "/";
                    port = 8000;
                    httpHeaders = [
                      {
                        name = "Host";
                        value = host;
                      }
                    ];
                  };
                  # s6 drops privileges to USERMAP_UID, which needs CAP_SETUID.
                  resources = {
                    requests = {
                      cpu = "100m";
                      memory = "512Mi";
                    };
                    limits = {
                      cpu = "1";
                      memory = "1536Mi";
                    };
                  };
                };
                volumes = [
                  {
                    name = "data";
                    hostPath = {
                      path = "/var/lib/paperless";
                      type = "DirectoryOrCreate";
                    };
                  }
                  {
                    name = "media";
                    hostPath = {
                      path = "/media/data/data/Paperless-data";
                      type = "DirectoryOrCreate";
                    };
                  }
                  {
                    name = "consume";
                    hostPath = {
                      path = "/media/data/Paperless-ingest";
                      type = "DirectoryOrCreate";
                    };
                  }
                ];
              };
            };
          };
        };

        paperless-tika = {
          metadata.namespace = "paperless";
          spec = {
            replicas = 1;
            selector.matchLabels.app = "paperless-tika";
            template = {
              metadata.labels.app = "paperless-tika";
              spec = {
                automountServiceAccountToken = false;
                securityContext.seccompProfile.type = "RuntimeDefault";
                containers.tika = {
                  image = "docker.io/apache/tika:latest@sha256:0f0fbd7f053a2a9941b816ce6d6974493f5527f40c4d3491f9c2cecec30e612c";
                  ports.http.containerPort = 9998;
                  readinessProbe.tcpSocket.port = 9998;
                  securityContext = {
                    allowPrivilegeEscalation = false;
                    capabilities.drop = ["ALL"];
                  };
                  resources = {
                    requests = {
                      cpu = "50m";
                      memory = "256Mi";
                    };
                    limits = {
                      cpu = "500m";
                      memory = "512Mi";
                    };
                  };
                };
              };
            };
          };
        };

        paperless-gotenberg = {
          metadata.namespace = "paperless";
          spec = {
            replicas = 1;
            selector.matchLabels.app = "paperless-gotenberg";
            template = {
              metadata.labels.app = "paperless-gotenberg";
              spec = {
                automountServiceAccountToken = false;
                securityContext.seccompProfile.type = "RuntimeDefault";
                containers.gotenberg = {
                  image = "docker.io/gotenberg/gotenberg:8@sha256:53073e798c8ef39ea2187e44cb67bab77894ea2509100b94c4fe3b461f7b2996";
                  ports.http.containerPort = 3000;
                  readinessProbe.tcpSocket.port = 3000;
                  securityContext = {
                    allowPrivilegeEscalation = false;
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
              };
            };
          };
        };

        paperless-redis = {
          metadata.namespace = "paperless";
          spec = {
            replicas = 1;
            selector.matchLabels.app = "paperless-redis";
            template = {
              metadata.labels.app = "paperless-redis";
              spec = {
                automountServiceAccountToken = false;
                securityContext.seccompProfile.type = "RuntimeDefault";
                containers.redis = {
                  image = "docker.io/library/redis:7@sha256:6b645a37f49b0546582468706b32e71a8b7fbb5ba4583d0f9e27a8004716b738";
                  args = ["--save" "" "--appendonly" "no"];
                  ports.http.containerPort = 6379;
                  readinessProbe.exec.command = ["redis-cli" "ping"];
                  # The image drops to its redis user with setpriv, which needs
                  # CAP_SETUID and a loosened no_new_privs.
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
              };
            };
          };
        };

        # Embeddings only: paperless posts text chunks here and nothing else.
        paperless-ollama = {
          metadata.namespace = "paperless";
          spec = {
            replicas = 1;
            strategy.type = "Recreate";
            selector.matchLabels.app = "paperless-ollama";
            template = {
              metadata.labels.app = "paperless-ollama";
              spec = {
                automountServiceAccountToken = false;
                securityContext.seccompProfile.type = "RuntimeDefault";
                containers.ollama = {
                  image = "docker.io/ollama/ollama:latest@sha256:7e8c7ba387b11b09dcce1eff1118b1ab433564ed263434a7730c209f2ee346f4";
                  env = [
                    {
                      name = "OLLAMA_HOST";
                      value = "0.0.0.0:11434";
                    }
                    {
                      name = "OLLAMA_MODELS";
                      value = "/root/.ollama";
                    }
                  ];
                  ports.http.containerPort = 11434;
                  volumeMounts = [
                    {
                      name = "models";
                      mountPath = "/root/.ollama";
                    }
                  ];
                  readinessProbe.exec.command = ["ollama" "list"];
                  readinessProbe.initialDelaySeconds = 10;
                  securityContext = {
                    allowPrivilegeEscalation = false;
                    capabilities.drop = ["ALL"];
                  };
                  resources = {
                    requests = {
                      cpu = "100m";
                      memory = "512Mi";
                    };
                    limits = {
                      cpu = "2";
                      memory = "2Gi";
                    };
                  };
                };
                volumes = [
                  {
                    name = "models";
                    hostPath = {
                      path = "/media/data/ollama";
                      type = "DirectoryOrCreate";
                    };
                  }
                ];
              };
            };
          };
        };
      };

      services = {
        paperless = {
          metadata.namespace = "paperless";
          spec = {
            selector.app = "paperless";
            ports.http = {
              port = 8000;
              targetPort = 8000;
            };
          };
        };
        paperless-tika = {
          metadata.namespace = "paperless";
          spec = {
            selector.app = "paperless-tika";
            ports.http = {
              port = 9998;
              targetPort = 9998;
            };
          };
        };
        paperless-gotenberg = {
          metadata.namespace = "paperless";
          spec = {
            selector.app = "paperless-gotenberg";
            ports.http = {
              port = 3000;
              targetPort = 3000;
            };
          };
        };
        paperless-redis = {
          metadata.namespace = "paperless";
          spec = {
            selector.app = "paperless-redis";
            ports.http = {
              port = 6379;
              targetPort = 6379;
            };
          };
        };
        paperless-ollama = {
          metadata.namespace = "paperless";
          spec = {
            selector.app = "paperless-ollama";
            ports.http = {
              port = 11434;
              targetPort = 11434;
            };
          };
        };
      };

      # The OIDC JSON holds the provider id, so the callback follows from it.
      pocketIDOIDCClients.paperless = {
        metadata.namespace = "paperless";
        spec = {
          name = "Paperless";
          description = "Document archive";
          callbackUrls = [
            "https://${host}/accounts/oidc/pocketid/login/callback/"
          ];
        };
      };

      ingresses.paperless = {
        metadata.namespace = "paperless";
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
                    name = "paperless";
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
