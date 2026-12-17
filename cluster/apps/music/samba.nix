_: {
  flake.k8sModules.samba = _: {
    kubernetes.resources = {
      onePasswordItems.samba = {
        metadata.namespace = "music";
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/qpealqbaljxmbvk567dmtypfwm";
      };

      deployments.samba = {
        metadata.namespace = "music";
        spec = {
          replicas = 1;
          strategy.type = "Recreate";
          selector.matchLabels.app = "samba";
          template = {
            metadata.labels.app = "samba";
            spec = {
              automountServiceAccountToken = false;
              securityContext.seccompProfile.type = "RuntimeDefault";
              containers.samba = {
                image = "docker.io/dperson/samba:latest@sha256:66088b78a19810dd1457a8f39340e95e663c728083efa5fe7dc0d40b2478e869";
                # dperson/samba takes its configuration as arguments, not as env.
                # -p would chown and chmod every path under the share on each start.
                command = ["/bin/sh" "-c"];
                args = [
                  ''
                    set -eu
                    exec /usr/bin/samba.sh \
                      -u "daniel;$SAMBA_PASSWORD" \
                      -s "data;/media/data;yes;no;no;daniel;daniel;daniel"
                  ''
                ];
                env = [
                  {
                    name = "TZ";
                    value = "Europe/Berlin";
                  }
                  {
                    name = "SAMBA_PASSWORD";
                    valueFrom.secretKeyRef = {
                      name = "samba";
                      key = "SAMBA_PASSWORD";
                    };
                  }
                ];
                ports.smb.containerPort = 445;
                readinessProbe = {
                  tcpSocket.port = 445;
                  initialDelaySeconds = 5;
                  periodSeconds = 10;
                };
                livenessProbe = {
                  tcpSocket.port = 445;
                  initialDelaySeconds = 30;
                  periodSeconds = 30;
                  failureThreshold = 5;
                };
                volumeMounts = [
                  {
                    name = "data";
                    mountPath = "/media/data";
                  }
                ];
                resources = {
                  requests = {
                    cpu = "10m";
                    memory = "64Mi";
                  };
                  limits = {
                    cpu = "300m";
                    memory = "512Mi";
                  };
                };
              };
              volumes = [
                {
                  name = "data";
                  hostPath = {
                    path = "/media/data";
                    type = "DirectoryOrCreate";
                  };
                }
              ];
            };
          };
        };
      };

      services.samba = {
        metadata.namespace = "music";
        spec = {
          selector.app = "samba";
          ports.smb = {
            port = 445;
            targetPort = 445;
          };
        };
      };
    };
  };
}
