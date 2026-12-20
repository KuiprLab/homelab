_: {
  flake.k8sModules.paperless = {config, ...}: let
    host = "paperless.${config.homelab.zone.int}";
    idp = "https://id.${config.homelab.zone.ext}";
  in {
    kubernetes.resources = {
      namespaces.paperless = {};

      # Only the Django key; PocketIDOIDCClient owns the OIDC client.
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
                  image = "ghcr.io/paperless-ngx/paperless-ngx:latest@sha256:c73251886e7a45378371a3995a8dd29868e2e0473b02caf8c1da40f24df52628";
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
                        name = "PAPERLESS_OIDC_CLIENT_ID";
                        valueFrom.secretKeyRef = {
                          name = "paperless-oidc-credentials";
                          key = "client_id";
                        };
                      }
                      {
                        name = "PAPERLESS_OIDC_CLIENT_SECRET";
                        valueFrom.secretKeyRef = {
                          name = "paperless-oidc-credentials";
                          key = "client_secret";
                        };
                      }
                      {
                        name = "PAPERLESS_SOCIALACCOUNT_PROVIDERS";
                        value = builtins.toJSON {
                          openid_connect = {
                            OAUTH_PKCE_ENABLED = false;
                            APPS = [
                              {
                                provider_id = "pocketid";
                                name = "Pocket-ID";
                                client_id = "$(PAPERLESS_OIDC_CLIENT_ID)";
                                secret = "$(PAPERLESS_OIDC_CLIENT_SECRET)";
                                settings = {
                                  server_url = idp;
                                  token_auth_method = "client_secret_basic";
                                  scope = ["openid" "profile" "email" "groups"];
                                };
                              }
                            ];
                          };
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
                  livenessProbe = {
                    httpGet = {
                      path = "/";
                      port = 8000;
                      httpHeaders = [
                        {
                          name = "Host";
                          value = host;
                        }
                      ];
                    };
                    initialDelaySeconds = 60;
                    periodSeconds = 20;
                  };
                  # s6 drops privileges to USERMAP_UID, which needs CAP_SETUID.
                  resources = {
                    requests = {
                      cpu = "100m";
                      memory = "1Gi";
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
                  image = "docker.io/apache/tika:latest@sha256:12c38d08541b5cfc5b2da7c1da8f561444fefed96a34ced42d3241c98f073864";
                  ports.http.containerPort = 9998;
                  volumeMounts = [
                    {
                      name = "tmp";
                      mountPath = "/tmp";
                    }
                  ];
                  readinessProbe.tcpSocket.port = 9998;
                  livenessProbe.tcpSocket.port = 9998;
                  securityContext = {
                    runAsNonRoot = true;
                    runAsUser = 35002;
                    runAsGroup = 35002;
                    allowPrivilegeEscalation = false;
                    readOnlyRootFilesystem = true;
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

        paperless-gotenberg = {
          metadata.namespace = "paperless";
          spec = {
            replicas = 1;
            selector.matchLabels.app = "paperless-gotenberg";
            template = {
              metadata.labels.app = "paperless-gotenberg";
              spec = {
                automountServiceAccountToken = false;
                securityContext = {
                  fsGroup = 1001;
                  seccompProfile.type = "RuntimeDefault";
                };
                containers.gotenberg = {
                  image = "docker.io/gotenberg/gotenberg:8@sha256:53073e798c8ef39ea2187e44cb67bab77894ea2509100b94c4fe3b461f7b2996";
                  ports.http.containerPort = 3000;
                  volumeMounts = [
                    {
                      name = "tmp";
                      mountPath = "/tmp";
                    }
                    {
                      name = "home";
                      mountPath = "/home/gotenberg";
                    }
                  ];
                  readinessProbe.tcpSocket.port = 3000;
                  livenessProbe.tcpSocket.port = 3000;
                  securityContext = {
                    runAsNonRoot = true;
                    runAsUser = 1001;
                    runAsGroup = 1001;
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
                    name = "tmp";
                    emptyDir = {};
                  }
                  {
                    name = "home";
                    emptyDir = {};
                  }
                ];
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
                  image = "docker.io/library/redis:7@sha256:19f8c410eb398a34e767a57c9fd37cb9fb6e8c7b34439db8e8b856d861c10669";
                  args = ["--save" "" "--appendonly" "no"];
                  ports.http.containerPort = 6379;
                  volumeMounts = [
                    {
                      name = "tmp";
                      mountPath = "/tmp";
                    }
                  ];
                  readinessProbe.exec.command = ["redis-cli" "ping"];
                  livenessProbe.exec.command = ["redis-cli" "ping"];
                  securityContext = {
                    runAsNonRoot = true;
                    runAsUser = 999;
                    runAsGroup = 999;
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
                    name = "tmp";
                    emptyDir = {};
                  }
                ];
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
                  image = "docker.io/ollama/ollama:latest@sha256:d77166071334b4e4f1047054cbf9492e444b2d34dcd4b4dea571ef3aeeed896d";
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
                    {
                      name = "tmp";
                      mountPath = "/tmp";
                    }
                  ];
                  readinessProbe.exec.command = ["ollama" "list"];
                  readinessProbe.initialDelaySeconds = 10;
                  livenessProbe.exec.command = ["ollama" "list"];
                  livenessProbe.initialDelaySeconds = 30;
                  securityContext = {
                    allowPrivilegeEscalation = false;
                    readOnlyRootFilesystem = true;
                    capabilities.drop = ["ALL"];
                  };
                  resources = {
                    requests = {
                      cpu = "50m";
                      memory = "256Mi";
                    };
                    limits = {
                      cpu = "1";
                      memory = "1Gi";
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
          notes = "Document archive";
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
