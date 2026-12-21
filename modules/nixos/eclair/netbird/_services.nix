# One entry per public service. Tofu renders a network resource and a reverse proxy
# service from it, and the gatus config takes one endpoint per key.
{
  beszel = {
    resource = "beszel-hub";
    host = "beszel-hub-anubis.monitoring.svc.cluster.local";
    port = 8080;
  };
  gotify = {
    resource = "gotify";
    host = "gotify-anubis.monitoring.svc.cluster.local";
    port = 8080;
  };
  igotify = {
    resource = "igotify";
    host = "igotify-anubis.monitoring.svc.cluster.local";
    port = 8080;
  };
  id = {
    resource = "pocket-id";
    host = "pocket-id-anubis.auth.svc.cluster.local";
    port = 8080;
  };
}
