_: {
  flake.k8sModules.netbird-operator = {
    config,
    kubenix,
    lib,
    pkgs,
    ...
  }: let
    chart = kubenix.lib.helm.fetch {
      chartUrl = "oci://ghcr.io/netbirdio/helm-charts/netbird-operator";
      chart = "netbird-operator";
      version = "0.10.0";
      sha256 = "gn7ixSrmFExR+FJOKJCuRcgd80kWneal8Sju/i8MHJc=";
    };

    # Helm signs the webhook pair during `helm template`, so every render would commit a
    # fresh private key. These edits drop its Secret and take only the CA from values.
    # Both replacements throw when a chart bump renames the text.
    patch = file: old: new: let
      text = builtins.readFile "${chart}/${file}";
    in
      if lib.hasInfix old text
      then builtins.replaceStrings [old] [new] text
      else throw "netbird-operator: ${file} lost the patched text, review the chart bump";

    helpersOld = ''
      {{- if (and .Values.webhook.tls.caCert .Values.webhook.tls.cert .Values.webhook.tls.key) -}}
      caCert: {{ .Values.webhook.tls.caCert | b64enc }}
      clientCert: {{ .Values.webhook.tls.cert | b64enc }}
      clientKey: {{ .Values.webhook.tls.key | b64enc }}'';

    helpersNew = ''
      {{- if .Values.webhook.tls.caCert -}}
      caCert: {{ .Values.webhook.tls.caCert | b64enc }}'';

    secretOld = ''
      {{- if not $.Values.webhook.enableCertManager }}
      apiVersion: v1
      kind: Secret
      metadata:
        name: {{ template "netbird-operator.webhookCertSecret" . }}
        namespace: {{ .Release.Namespace }}
        labels:
      {{ include "netbird-operator.labels" . | indent 4 }}
      type: kubernetes.io/tls
      data:
        ca.crt: {{ $tls.caCert }}
        tls.crt: {{ $tls.clientCert }}
        tls.key: {{ $tls.clientKey }}
      {{- else }}'';

    secretNew = ''{{- if $.Values.webhook.enableCertManager }}'';

    patchedChart = pkgs.runCommandLocal "netbird-operator-chart" {} ''
      cp -r ${chart} $out
      chmod -R u+w $out
      cp ${pkgs.writeText "_helpers.tpl" (patch "templates/_helpers.tpl" helpersOld helpersNew)} $out/templates/_helpers.tpl
      cp ${pkgs.writeText "webhook.yaml" (patch "templates/webhook.yaml" secretOld secretNew)} $out/templates/webhook.yaml
    '';
  in {
    kubernetes.resources = {
      namespaces.netbird = {};

      onePasswordItems = {
        netbird-mgmt-api-key = {
          metadata.namespace = "netbird";
          spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/jeq5sj35lvsyvug7csqktebajq";
        };

        # The webhook pair never enters the render, so it cannot leak into git.
        "netbird-operator-tls" = {
          metadata.namespace = "netbird";
          spec.itemPath = "vaults/nx7gmbfnkdmworfnqpyqivoypq/items/e4v5s6c4ursdyz3es4ogvd2ivi";
        };
      };

      networkRouters.sorbet = {
        metadata.namespace = "netbird";
        spec = {
          # The zone must exist in the NetBird dashboard before this reconciles.
          dnsZoneRef.name = "k8s.${config.homelab.zone.int}";
          workloadOverride = {
            # The chart default is 3 pods, and each pod joins as its own NetBird peer.
            replicas = 1;
            podTemplate.spec.containers = [
              {
                name = "netbird";
                resources.limits = {
                  cpu = "500m";
                  memory = "512Mi";
                };
              }
              {
                name = "kube-egress-forwarder";
                resources.limits = {
                  cpu = "200m";
                  memory = "128Mi";
                };
              }
            ];
          };
        };
      };

      # serviceRef carries no namespace, so the resource sits next to the service.
      networkResources.int-edge = {
        metadata.namespace = "traefik";
        spec = {
          networkRouterRef = {
            name = "sorbet";
            namespace = "netbird";
          };
          serviceRef.name = "traefik";
          groups = [{name = "All";}];
        };
      };
    };

    kubernetes.helm.releases.netbird-operator = {
      namespace = "netbird";
      noHooks = true;
      # The NetworkRouter below needs the CRD in the render.
      includeCRDs = true;
      chart = patchedChart;
      values = {
        # The chart defaults to the NetBird cloud API. Without this the operator
        # never reaches our own management server.
        managementURL = "https://netbird.${config.homelab.zone.ext}";
        cluster.name = "sorbet";

        # No cert-manager in the cluster. The CA below must match ca.crt in the
        # 1Password item, or every admission call fails verification.
        webhook = {
          enableCertManager = false;
          tls.caCert = builtins.readFile ./_netbird-operator/ca.crt;
          # A stale cert must never block pod creation on a one-node cluster.
          failurePolicy = "Ignore";
        };

        operator = {
          securityContext.readOnlyRootFilesystem = true;
          resources = {
            requests = {
              cpu = "10m";
              memory = "64Mi";
            };
            limits = {
              cpu = "200m";
              memory = "256Mi";
            };
          };
          tolerations = [
            {
              key = "node-role.kubernetes.io/control-plane";
              operator = "Exists";
              effect = "NoSchedule";
            }
          ];
        };
      };
    };
  };
}
