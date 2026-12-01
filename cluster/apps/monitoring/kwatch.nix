_: {
  flake.k8sModules.kwatch = {
    config,
    kubenix,
    ...
  }: let
    env = config.homelab.env;
    clusterName =
      if env == "dev"
      then "sorbet-dev"
      else "sorbet";

    # kwatch reads every credential from a mounted Secret, so its whole config lives
    # in one. Only the gotify token is secret, and the provisioner mints that.
    configYaml = ''
      app:
        clusterName: ${clusterName}
        environment: ${
        if env == "dev"
        then "non-production"
        else "production"
      }
        communityProvider: gotify
      alert:
        gotify:
          url: http://gotify.monitoring.svc.cluster.local
          token: ''${file:/tokens/kwatch}
    '';
  in {
    kubernetes.resources.secrets.kwatch = {
      metadata.namespace = "monitoring";
      stringData."config.yaml" = configYaml;
    };

    # The upstream chart owns the Deployment, PVC, RBAC and the KwatchConfig CRD.
    kubernetes.helm.releases.kwatch = {
      namespace = "monitoring";
      # The chart puts its control-plane lease Role in kube-system under the same
      # name it uses elsewhere; a blanket namespace override collides with it.
      overrideNamespace = false;
      chart = kubenix.lib.helm.fetch {
        repo = "https://kwatch.dev/charts";
        chart = "kwatch";
        version = "1.3.0";
        sha256 = "CwQZBpobhrwSspVJkmyYCXbdijrtT74tUa/A5Wny1tg=";
      };
      values = {
        fullnameOverride = "kwatch";
        configSecretName = "kwatch";
        # Secrets belong to 1Password. kwatch only hashes them, and the grant is
        # cluster-wide, so the checks that need them stay off.
        watch.secrets = false;
        persistence = {
          size = "2Gi";
          storageClass = "local-path";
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
        extraVolumes = [
          {
            name = "gotify-token";
            secret.secretName = "gotify-app-tokens";
          }
        ];
        extraVolumeMounts = [
          {
            name = "gotify-token";
            mountPath = "/tokens";
          }
        ];
      };
    };
  };
}
