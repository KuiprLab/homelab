_: {
  flake.k8sModules.music = _: {
    kubernetes.resources.namespaces.music = {};
  };
}
