{lib, ...}: {
  # Both zones collapse onto one wildcard, so dev needs one certificate and no new
  # DNS record when an app moves between int and ext.
  homelab.zone = {
    int = "dev.kuipr.de";
    ext = "dev.kuipr.de";
  };

  # A dev cluster runs one copy of everything. api.defaults matches on kind, so
  # the cap costs no per-app line.
  kubernetes.api.defaults = [
    {
      kind = "Deployment";
      default.spec.replicas = lib.mkForce 1;
    }
    {
      kind = "StatefulSet";
      default.spec.replicas = lib.mkForce 1;
    }
  ];
}
