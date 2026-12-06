terraform {
  required_version = ">= 1.8"

  required_providers {
    netbird = {
      source  = "netbirdio/netbird"
      version = "0.0.11"
    }
  }
}

# NB_PAT carries the token, so no secret enters this tree.
provider "netbird" {
  management_url = "https://${var.domain}"
}
