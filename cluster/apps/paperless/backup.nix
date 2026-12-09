_: {
  # Nightly export, then one rclone sync per remote. The export runs in the same
  # image that wrote the database; rclone runs in its own.
  flake.k8sModules.paperless-backup = _: {
    kubernetes.resources = {
      onePasswordItems.paperless-backup-ping = {
        metadata.namespace = "paperless";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/joa5ssqclnikv6qr6mtkfbgmze";
      };

      onePasswordItems.paperless-rclone = {
        metadata.namespace = "paperless";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/uvikhvjthciutt26qgnusc2nau";
      };

      cronJobs.paperless-backup = {
        metadata.namespace = "paperless";
        spec = {
          schedule = "30 1 * * *";
          concurrencyPolicy = "Forbid";
          successfulJobsHistoryLimit = 1;
          failedJobsHistoryLimit = 1;
          jobTemplate.spec = {
            backoffLimit = 1;
            # kubenix 1.36 knows the field on the Job, not on the CronJob.
            ttlSecondsAfterFinished = 600;
            template.spec = {
              restartPolicy = "Never";
              automountServiceAccountToken = false;
              securityContext = {
                runAsUser = 315;
                runAsGroup = 315;
                fsGroup = 315;
                seccompProfile.type = "RuntimeDefault";
              };
              initContainers.export = {
                image = "ghcr.io/paperless-ngx/paperless-ngx:latest@sha256:8508853b8a0f8394074260957d0be186c8c64f346973b24a7583de4580f306b9";
                # The old unit ran the exporter as root too: the export directory is
                # a DirectoryOrCreate owned by root, and the exporter must write there.
                securityContext = {
                  runAsUser = 0;
                  runAsGroup = 0;
                };
                # The image entrypoint prepares the environment; only args change.
                args = [
                  "document_exporter"
                  "../export"
                  "--no-thumbnail"
                  "--no-progress-bar"
                  "--no-color"
                  "--compare-checksums"
                  "--delete"
                ];
                env = [
                  {
                    name = "PAPERLESS_DBENGINE";
                    value = "sqlite";
                  }
                  {
                    # The entrypoint waits for it before running the command.
                    name = "PAPERLESS_REDIS";
                    value = "redis://paperless-redis:6379";
                  }
                  {
                    # The exporter writes files; the embedding migration is dead weight.
                    name = "PAPERLESS_AI_ENABLED";
                    value = "false";
                  }
                  # The image's init chowns data and media to this pair while it runs
                  # as root, so an unset default (1000) locks out the 315 hub.
                  {
                    name = "USERMAP_UID";
                    value = "315";
                  }
                  {
                    name = "USERMAP_GID";
                    value = "315";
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
                    name = "PAPERLESS_SECRET_KEY";
                    valueFrom.secretKeyRef = {
                      name = "paperless";
                      key = "PAPERLESS_SECRET_KEY";
                    };
                  }
                ];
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
                    name = "export";
                    mountPath = "/usr/src/paperless/export";
                  }
                  {
                    # The entrypoint refuses to start unless the consume dir is writable.
                    name = "consume";
                    mountPath = "/usr/src/paperless/consume";
                  }
                ];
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
              containers.rclone = {
                image = "docker.io/rclone/rclone:1@sha256:62dae32d3bf7a5d665b6bdb184ae8a154f94a4ef3481de0172d9f25768166134";
                env = [
                  {
                    # healthchecks.io: a run that never starts is silence, and the
                    # check notices that as well.
                    name = "PING_URL";
                    valueFrom.secretKeyRef = {
                      name = "paperless-backup-ping";
                      key = "url";
                      optional = true;
                    };
                  }
                ];
                command = ["/bin/sh" "-c"];
                # A low request rate keeps the remote's limits intact.
                args = [
                  ''
                    set -eu
                    ping() {
                      [ -n "''${PING_URL:-}" ] || return 0
                      wget -q -O /dev/null --timeout=10 "$1" || true
                    }

                    ping "''${PING_URL:-}/start"
                    # rclone refreshes the OAuth token and wants to save it; the
                    # Secret mount is read-only, so work from a copy.
                    cp /config/rclone.conf /tmp/rclone.conf

                    if rclone sync /export gdrive:paperless-backup \
                        --config /tmp/rclone.conf --fast-list \
                        --transfers 2 --checkers 4; then
                      ping "''${PING_URL:-}"
                    else
                      ping "''${PING_URL:-}/fail"
                      exit 1
                    fi
                  ''
                ];
                volumeMounts = [
                  {
                    name = "export";
                    mountPath = "/export";
                  }
                  {
                    name = "rclone";
                    mountPath = "/config";
                    readOnly = true;
                  }
                ];
                resources = {
                  requests = {
                    cpu = "20m";
                    memory = "64Mi";
                  };
                  limits = {
                    cpu = "500m";
                    memory = "256Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "data";
                  hostPath.path = "/var/lib/paperless";
                }
                {
                  name = "media";
                  hostPath.path = "/media/data/data/Paperless-data";
                }
                {
                  name = "export";
                  hostPath = {
                    path = "/media/data/Paperless-export";
                    type = "DirectoryOrCreate";
                  };
                }
                {
                  name = "consume";
                  emptyDir = {};
                }
                {
                  name = "rclone";
                  secret = {
                    secretName = "paperless-rclone";
                    # The item stores the config as a file field; rclone wants a name.
                    items = [
                      {
                        key = "conf";
                        path = "rclone.conf";
                      }
                    ];
                  };
                }
              ];
            };
          };
        };
      };
    };
  };
}
