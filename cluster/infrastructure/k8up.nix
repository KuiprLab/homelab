{lib, ...}: let
  # k8up backs up the PersistentVolumeClaims of the namespace its Schedule lives
  # in, and reads the repository credentials from there too, so each namespace
  # that holds state gets a Schedule and a Secret of its own.
  namespaces = ["auth" "monitoring" "traefik" "homeassistant" "unifi"];

  secretName = ns: "k8up-${ns}";

  schedule = ns: {
    apiVersion = "k8up.io/v1";
    kind = "Schedule";
    metadata = {
      name = "cluster";
      namespace = ns;
    };
    spec = {
      backend = {
        repoPasswordSecretRef = {
          name = secretName ns;
          key = "repo-password";
        };
        s3 = {
          endpoint = "s3.eu-central-003.backblazeb2.com";
          bucket = "kuipr-restic";
          accessKeyIDSecretRef = {
            name = secretName ns;
            key = "access-key-id";
          };
          secretAccessKeySecretRef = {
            name = secretName ns;
            key = "secret-access-key";
          };
        };
      };
      # Only PVCs annotated k8up.io/backup=true are taken.
      backup = {
        schedule = "0 2 * * *";
      };
      prune = {
        schedule = "0 4 * * 0";
        # Retention belongs to prune in this version, not to backup.
        retention = {
          keepDaily = 7;
          keepWeekly = 4;
          keepMonthly = 6;
        };
      };
      check.schedule = "0 5 * * 0";
    };
  };
in {
  flake.k8sDocs.k8up-schedules = map schedule namespaces;

  flake.k8sModules.k8up = {kubenix, ...}: {
    kubernetes.resources = {
      namespaces.k8up = {};

      onePasswordItems = lib.genAttrs (map secretName namespaces) (name: {
        metadata.namespace = lib.removePrefix "k8up-" name;
        spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/lexjcrea3ysdctst5nobvgudey";
      });
    };

    # PVC backup: restic repositories on B2, one per namespace. hostPath data
    # (music, paperless, ollama models) is not a PVC and stays with the restic
    # unit on the node.
    kubernetes.helm.releases.k8up = {
      namespace = "k8up";
      noHooks = true;
      # Its own CRDs live in the chart; without them the Schedules cannot apply.
      # Helm never upgrades them, so a chart bump needs eyeballing.
      includeCRDs = true;
      chart = kubenix.lib.helm.fetch {
        repo = "https://k8up-io.github.io/k8up";
        chart = "k8up";
        version = "4.10.1";
        sha256 = "nYzhGeDWDGW39+CFll/h1snD322L+B7x7zEZ1h25ntQ=";
      };
      values = {
        replicaCount = 1;
        resources = {
          requests = {
            cpu = "20m";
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
}
