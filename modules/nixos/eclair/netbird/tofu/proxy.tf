resource "netbird_reverse_proxy_service" "cluster" {
  for_each = var.proxy_services

  name             = each.key
  domain           = "${each.key}.${var.ext_domain}"
  mode             = "http"
  enabled          = true
  pass_host_header = true

  targets = [{
    target_id   = netbird_network_resource.service[each.key].id
    target_type = "domain"
    host        = each.value.host
    port        = each.value.port
    protocol    = "http"
  }]

  auth = {}
}
