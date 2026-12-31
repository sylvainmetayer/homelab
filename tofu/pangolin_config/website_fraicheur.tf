# Resource, target and monitors: local.websites (websites.tf).
#
# Fraîcheur (role fraicheur, our own image): room temperatures, and when to move
# shutters, windows and the thermostat. It trusts Remote-User and lets in
# whoever Pangolin does, so the Pocket ID group `fraicheur` is the only door:
# no path rule here. Its role is created with no member.
locals {
  fraicheur_website = {
    name      = "Fraicheur"
    subdomain = "maison"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "fraicheur"
    backup    = true

    # `/` answers 401 without Remote-User, which the access token does not set.
    monitor_path = "/sante"

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Vie perso"
      description = "Températures, volets, aérations et chauffage"
      icon        = "mdi-home-thermometer-outline"
    }

    target = {
      site_id = pangolin_site.proxmox_docker.id
      ip      = "fraicheur" # container_name, ansible/roles/fraicheur
      port    = 8080
      hc_path = "/sante"
    }
  }
}

output "uptime_backup_fraicheur_url" {
  description = "Fraicheur - Uptime kuma backup push URL"
  value       = local.backup_push_urls["fraicheur"]
  sensitive   = true
}
