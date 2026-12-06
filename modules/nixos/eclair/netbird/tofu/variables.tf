variable "domain" {
  description = "Public name of the management server."
  type        = string
}

variable "ext_domain" {
  description = "Zone that the reverse proxy publishes."
  type        = string
}
