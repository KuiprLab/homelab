_: {
  # The chart ships its CRDs under crds/, which kubenix drops unless includeCRDs
  # is set. Flux applies this render, so a chart bump moves the CRDs with it.
  flake.k8sModules.pocket-id-operator = {kubenix, ...}: {
    kubernetes.resources.namespaces.pocket-id-operator-system = {};

    kubernetes.helm.releases.pocket-id-operator = {
      namespace = "pocket-id-operator-system";
      # Keep the namespace override off the cluster-scoped CRDs.
      overrideNamespace = false;
      includeCRDs = true;
      chart = kubenix.lib.helm.fetch {
        chartUrl = "oci://ghcr.io/aclerici38/charts/pocket-id-operator";
        chart = "pocket-id-operator";
        version = "1.0.0";
        sha256 = "S8bpX0qWhXZRc2yNJ/Yh5SDiUQrMQPm5/JESqSM0yPg=";
      };
    };
  };
}
