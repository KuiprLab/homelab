{
  config,
  lib,
  ...
}: let
  objects = config.kubernetes.objects;
  ofKind = kind: builtins.filter (o: o.kind == kind) objects;
  containersOf = o: (o.spec.template.spec.containers or []) ++ (o.spec.template.spec.initContainers or []);
in {
  test = {
    name = "cluster-assertions";
    description = "Invariants the rendered cluster must keep.";

    assertions =
      [
        {
          assertion = builtins.all (
            d: builtins.all (c: (c.resources.requests or null) != null) (containersOf d)
          ) (ofKind "Deployment");
          message = "every Deployment container must set resources.requests";
        }
        {
          assertion = builtins.all (
            d: builtins.all (c: (c.resources.limits or null) != null) (containersOf d)
          ) (ofKind "Deployment");
          message = "every Deployment container must set resources.limits";
        }
        {
          assertion = builtins.all (i: (i.spec.tls or []) != []) (ofKind "Ingress");
          message = "every Ingress must terminate TLS";
        }
        {
          assertion = builtins.all (
            i:
              builtins.all (
                r: let
                  host = r.host or "";
                  ext =
                    lib.hasSuffix ".${config.homelab.zone.ext}" host
                    && !(lib.hasSuffix ".${config.homelab.zone.int}" host);
                in
                  !ext
                  || builtins.all (
                    p: lib.hasSuffix "-anubis" (p.backend.service.name or "")
                  ) ((r.http or {}).paths or [])
              ) (i.spec.rules or [])
          ) (ofKind "Ingress");
          message = "every ext-zone Ingress must route through an *-anubis Service";
        }
        {
          assertion = builtins.all (
            o: (o.metadata.namespace or "default") != "default"
          ) (builtins.filter (o: !(builtins.elem o.kind ["Namespace" "ClusterRole" "ClusterRoleBinding" "CustomResourceDefinition" "IngressClass"])) objects);
          message = "every namespaced object must name a namespace";
        }
        {
          # A Service without a selector is fine only when something hands it
          # endpoints by hand, which is how a host service joins the cluster.
          assertion = builtins.all (
            s:
              (s.spec.selector or null)
              != null
              || (s.spec.type or "") == "ExternalName"
              || builtins.any (
                e:
                  e.metadata.name
                  == s.metadata.name
                  && (e.metadata.namespace or "default") == (s.metadata.namespace or "default")
              )
              (ofKind "Endpoints")
          ) (ofKind "Service");
          message = "every Service must select pods or have hand-made Endpoints";
        }
        {
          # A title lookup breaks the moment two items share a title, and it costs
          # three API reads instead of one. Every itemPath names the uuid.
          assertion = builtins.all (
            i: builtins.match "vaults/[a-z0-9]+/items/[a-z0-9]{26}" i.spec.itemPath != null
          ) (ofKind "OnePasswordItem");
          message = "every OnePasswordItem must use the item uuid, not its title";
        }
        {
          # Helm signs a chart's TLS pair at template time and commits the key.
          assertion = builtins.all (s: !((s.data or {}) ? "tls.key")) (ofKind "Secret");
          message = "no rendered Secret may carry a private key; keep the pair in 1Password";
        }
        {
          # With failurePolicy Ignore, an empty caBundle turns the webhook off and nothing reports it.
          assertion = builtins.all (w: (w.clientConfig.caBundle or "") != "") (
            builtins.concatMap (m: m.webhooks or []) (
              ofKind "MutatingWebhookConfiguration" ++ ofKind "ValidatingWebhookConfiguration"
            )
          );
          message = "every admission webhook must carry a caBundle";
        }
      ]
      # A chart that renders a Helm test Pod would deploy it as a real workload.
      ++ lib.optional (ofKind "Pod" != []) {
        assertion = false;
        message = "no bare Pods: charts must render with noHooks = true";
      }
      # cluster/env/_dev.nix caps a workload at one replica. This proves the cap reached
      # the objects, including the ones a chart renders.
      ++ lib.optional (config.homelab.env == "dev") {
        assertion =
          builtins.all (o: (o.spec.replicas or 1) <= 1) (ofKind "Deployment" ++ ofKind "StatefulSet");
        message = "a dev workload must not run more than one replica";
      };
  };
}
