{
  annotations ? {},
  host,
  namespace,
  path ? "/",
  pathType ? "Prefix",
  port,
  service,
}: let
  metadata =
    if annotations == {}
    then {inherit namespace;}
    else {inherit annotations namespace;};
in {
  inherit metadata;
  spec = {
    ingressClassName = "traefik";
    tls = [{hosts = [host];}];
    rules = [
      {
        inherit host;
        http.paths = [
          {
            inherit path pathType;
            backend.service = {
              name = service;
              port.number = port;
            };
          }
        ];
      }
    ];
  };
}
