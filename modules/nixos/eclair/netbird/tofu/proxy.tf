locals {
  # Domain label to the resource that reaches the service, plus the service port.
  cluster_services = {
    beszel  = { resource = netbird_network_resource.beszel, port = 8090 }
    gotify  = { resource = netbird_network_resource.gotify, port = 80 }
    igotify = { resource = netbird_network_resource.igotify, port = 8080 }
    id      = { resource = netbird_network_resource.pocket-id, port = 1411 }
  }
}

resource "netbird_reverse_proxy_service" "cluster" {
  for_each = local.cluster_services

  name             = each.key
  domain           = "${each.key}.${var.ext_domain}"
  mode             = "http"
  enabled          = true
  pass_host_header = true

  targets = [{
    target_id   = each.value.resource.id
    target_type = "domain"
    host        = each.value.resource.address
    port        = each.value.port
    protocol    = "http"
  }]

  auth = {}
}
