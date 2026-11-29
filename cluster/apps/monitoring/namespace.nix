_: {
  flake.k8sModules.monitoring = _: {
    kubernetes.resources.namespaces.monitoring = {};
  };
}
