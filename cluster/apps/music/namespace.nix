_: {
  flake.k8sModules.music = _: {
    kubernetes.resources = {
      namespaces.music = {};

      # The Mullvad key pair lives in secrets/sorbet/gluetun.env, not in the render.
      # Create it by hand; Flux skips it instead of emptying it every cycle.
      secrets.gluetun = {
        metadata = {
          namespace = "music";
          annotations."kustomize.toolkit.fluxcd.io/reconcile" = "disabled";
        };
        type = "Opaque";
      };
    };
  };
}
