# Resource, target and monitors: local.websites (websites.tf).
#
# Fraîcheur (role fraicheur, our own image): room temperatures, and when to move
# shutters, windows and the thermostat. It trusts Remote-User and lets in
# whoever Pangolin does, so the Pocket ID group `fraicheur` is the only door,
# with one exception: the answers from a notification below. Its role is created
# with no member.
locals {
  # « Fait » and « Pas cette fois » in the notification: ntfy's `http` action, a
  # POST from the phone to /c/<token>/<answer> with no session, then the redirect
  # to /c/<token>, hence `*` (both depths). ACCEPT; the token is the only
  # credential: 128 random bits, one per announcement, a week, 404 otherwise. It
  # shows that announcement and writes its answer. These two routes never read
  # Remote-User, which nothing strips on an ACCEPT, and nothing else of Fraîcheur
  # is under `/c/`.
  fraicheur_answer_paths = {
    "/c/*" = 2
  }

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
