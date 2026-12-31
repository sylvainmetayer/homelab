# Resource, target and monitors: local.websites (websites.tf).
#
# Popote (role popote, our own image): meals, shopping list and recipes of the
# household, on the phone. It trusts Remote-User and lets in whoever Pangolin
# does, so the Pocket ID group `popote` is the only door, with one exception:
# the calendar feed below. Its role is created with no member.
locals {
  # The household's meals in the phones' calendars, which subscribe from their
  # own servers (Google, Apple, Infomaniak) with no SSO session. ACCEPT; the
  # path holds a 128-bit secret, compared in constant time, 404 otherwise. It is
  # created, renewed and stopped in Popote. This route never reads Remote-User,
  # which nothing strips on an ACCEPT, and the feed names no person, absence or
  # allergy. One segment: nothing else of Popote is under `/agenda/`.
  popote_calendar_paths = {
    "/agenda/*.ics" = 2
  }

  popote_website = {
    name      = "Popote"
    subdomain = "popote"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "popote"
    backup    = true

    # `/` answers 403 without Remote-User, which the access token does not set.
    monitor_path = "/healthz"

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Vie perso"
      description = "Repas de la semaine, courses et recettes"
      icon        = "mdi-pot-steam-outline"
    }

    target = {
      site_id = pangolin_site.proxmox_docker.id
      ip      = "popote" # container_name, ansible/roles/popote
      port    = 8080
      hc_path = "/healthz"
    }
  }
}

output "uptime_backup_popote_url" {
  description = "Popote - Uptime kuma backup push URL"
  value       = local.backup_push_urls["popote"]
  sensitive   = true
}
