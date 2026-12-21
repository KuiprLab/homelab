{
  anubisPort = 8080;

  # One entry per public ext service. The key is the public subdomain, resource
  # the cluster Service/deployment name, port the app's Service port. The entry
  # feeds the Ingress, its Anubis proxy, the NetBird reverse proxy and gatus.
  services = {
    beszel = {
      resource = "beszel-hub";
      namespace = "monitoring";
      port = 8090;
    };
    gotify = {
      resource = "gotify";
      namespace = "monitoring";
      port = 80;
    };
    igotify = {
      resource = "igotify";
      namespace = "monitoring";
      port = 8080;
    };
    id = {
      resource = "pocket-id";
      namespace = "auth";
      port = 1411;
    };
  };
}
