# Resource, target and monitors: local.websites (websites.tf). No backup
# monitor (nothing persisted).
#
# Gazette (immich role, files/gazette.py): recent Immich photos to share to the
# Famileo app from the phone. It holds an Immich API key and has no login: its
# own role, created with no member (join the Pocket ID group `gazette`), and the
# page itself answers to one Remote-User only, so the healthcheck token sees no
# photo (the monitor probes /healthz: `/` answers it 403).
# No path bypass, no home-IP rule (it would carry no Remote-User).
#
# The container needs the SOPS key immich_gazette_photos_key: set it before
# applying this, or the monitor stays down.
locals {
  gazette_website = {
    name      = "Gazette"
    subdomain = "gazette"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "gazette"

    # `/` answers 403 without Remote-User, which the access token does not set.
    monitor_path = "/healthz"

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Photos et médias"
      description = "Photos récentes à partager sur Famileo"
      icon        = "mdi-newspaper-variant-outline"
    }

    target = {
      site_id = pangolin_site.pi.id
      ip      = "gazette"
      port    = 8080
      hc_path = "/healthz"
    }
  }
}

# The « Voyages » tab reads TREK's /api/v1/trips from the house. The PASS rules
# of those routes (trek_site_trips, trek_site_trip, website_trek.tf) come before
# trek_home_ip: they want Pangolin's authentication even from home, hence this
# token. TREK then wants its own API key.
resource "pangolin_resource_access_token" "gazette_trek" {
  resource_id = pangolin_resource.website["trek"].id
  title       = "${pangolin_resource.website["trek"].name} Gazette"
}

output "gazette_trek_access_token" {
  description = "Gazette - En-têtes Pangolin de ses lectures de l'API de TREK"
  value = {
    "P-Access-Token-Id" = tostring(pangolin_resource_access_token.gazette_trek.id)
    "P-Access-Token"    = pangolin_resource_access_token.gazette_trek.token
  }
  sensitive = true
}
