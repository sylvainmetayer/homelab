# Resource, target and monitors: local.websites (websites.tf).
#
# Popote (role popote, our own image): meals, shopping list and recipes of the
# household, on the phone. No path bypass: it trusts Remote-User, and refuses
# any account missing from popote_accounts. Its role is created with no member
# (join the Pocket ID group `popote`).
locals {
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
