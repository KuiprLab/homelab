variable "domain" {
  description = "Public name of the management server."
  type        = string
}

variable "ext_domain" {
  description = "Zone that the reverse proxy publishes."
  type        = string
}

variable "int_hosts" {
  description = "Internal names that the cluster ingress serves, from _constants.nix."
  type        = set(string)
}

variable "proxy_services" {
  description = "Public label to the resource name, cluster DNS name and port."
  type = map(object({
    host     = string
    port     = number
    resource = string
  }))
}
