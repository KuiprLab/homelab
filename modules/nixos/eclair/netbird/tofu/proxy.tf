locals {
  # Domain label to the serviceRef that the operator resolved, plus the service port.
  cluster_services = {
    beszel  = { description = "beszel-hub/monitoring", port = 8090 }
    gotify  = { description = "gotify/monitoring", port = 80 }
    igotify = { description = "igotify/monitoring", port = 8080 }
    id      = { description = "pocket-id/auth", port = 1411 }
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
    target_id   = local.resources[each.value.description].id
    target_type = "host"
    host        = trimsuffix(local.resources[each.value.description].address, "/32")
    port        = each.value.port
    protocol    = "http"
  }]

  auth = {}
}
