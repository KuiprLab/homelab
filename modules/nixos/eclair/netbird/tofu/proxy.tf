locals {
  # Domain label to NetBird service name. Every target is traefik, which routes on
  # the Host header that the proxy passes through.
  cluster_services = {
    beszel  = "beszel"
    gotify  = "gotify"
    igotify = "igotify"
    id      = "pocket-id"
  }
}

resource "netbird_reverse_proxy_service" "cluster" {
  for_each = local.cluster_services

  name             = each.value
  domain           = "${each.key}.${var.ext_domain}"
  mode             = "http"
  enabled          = true
  pass_host_header = true

  targets = [{
    target_id   = data.netbird_network_resource.edge.id
    target_type = "subnet"
    port        = 80
    protocol    = "http"
  }]

  auth = {}
}
