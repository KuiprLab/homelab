_: {
  # The chart ships no CRD, so this vendored copy stays. It matches the operator
  # 1.12.1 that chart 2.4.3 deploys.
  flake.k8sFiles.onepassword-crd = builtins.readFile ./_onepassword/onepassworditems.yaml;

  flake.k8sDocs.onepassword = [
    {
      apiVersion = "v1";
      kind = "Namespace";
      metadata.name = "onepassword";
    }
    {
      apiVersion = "v1";
      kind = "Secret";
      metadata = {
        name = "1pass-connect";
        namespace = "onepassword";
      };
      type = "Opaque";
      stringData = {
        # Placeholder: replace with `op connect server create`. Connect cannot be
        # handed its own credentials by the operator it starts.
        "1password-credentials.json" = builtins.toJSON {
          verifier = {};
          encCredentials = {};
          version = "2";
          deviceUuid = "";
        };
      };
    }
    {
      apiVersion = "v1";
      kind = "Secret";
      metadata = {
        name = "1pass-operator";
        namespace = "onepassword";
      };
      type = "Opaque";
      stringData.token = "placeholder";
    }
    {
      apiVersion = "source.toolkit.fluxcd.io/v1";
      kind = "HelmRepository";
      metadata = {
        name = "connect-helm-charts";
        namespace = "onepassword";
      };
      spec = {
        interval = "24h";
        url = "https://1password.github.io/connect-helm-charts";
      };
    }
    {
      apiVersion = "helm.toolkit.fluxcd.io/v2";
      kind = "HelmRelease";
      metadata = {
        name = "onepassword";
        namespace = "onepassword";
      };
      spec = {
        interval = "10m";
        chart.spec = {
          chart = "connect";
          version = "2.4.3";
          sourceRef = {
            kind = "HelmRepository";
            name = "connect-helm-charts";
            namespace = "onepassword";
          };
        };
        install = {
          createNamespace = true;
          crds = "Create";
          remediation.retries = 3;
        };
        upgrade = {
          crds = "CreateReplace";
          remediation.retries = 3;
        };
        values = {
          connect = {
            credentialsName = "1pass-connect";
            api.serviceMonitor.enabled = false;
            hpa.enabled = false;
          };
          operator = {
            create = true;
            autoRestart = true;
            token = {
              name = "1pass-operator";
              key = "token";
            };
            hpa.enabled = false;
          };
        };
      };
    }
  ];
}
