terraform {
  required_version = "~> 1.13"

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.0"
    }
    ovh = {
      source  = "ovh/ovh"
      version = "< 3.0.0"
    }
    sops = {
      source  = "carlpett/sops"
      version = "~> 1.3"
    }
  }
}

provider "cloudflare" {
  api_token = local.cloudflare_api_token
}

# OVH_APPLICATION_KEY/SECRET, OVH_CONSUMER_KEY : chargés par mise depuis secrets/secrets.sops.yaml
provider "ovh" {
  endpoint = "ovh-eu"
}
