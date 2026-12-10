# One entry per public service. Tofu renders a network resource and a reverse proxy
# service from it, and the gatus config takes one endpoint per key.
{
  beszel = {
    resource = "beszel-hub";
    host = "beszel-hub.monitoring.svc.cluster.local";
    port = 8090;
  };
  gotify = {
    resource = "gotify";
    host = "gotify.monitoring.svc.cluster.local";
    port = 80;
  };
  igotify = {
    resource = "igotify";
    host = "igotify.monitoring.svc.cluster.local";
    port = 8080;
  };
  id = {
    resource = "pocket-id";
    host = "pocket-id.auth.svc.cluster.local";
    port = 1411;
  };
}
