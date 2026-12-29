# Resource, target and monitors: local.websites (websites.tf).
#
# Homebox: home inventory (items, locations, receipts, warranties). Web
# interface behind the SSO, with no path opened around it.
locals {
  homebox_website = {
    name      = "Homebox"
    subdomain = "homebox"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "homebox"
    backup    = true

    # En pause depuis le 26/12/2026 (docs/runbooks/app-en-pause.md). Égal à
    # homebox_enabled (ansible/host_vars/docker/variables.yaml).
    enabled = false

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Vie perso"
      description = "Inventaire de la maison"
      icon        = "homebox"
    }

    target = {
      site_id = pangolin_site.proxmox_docker.id
      ip      = "homebox"
      port    = 7745
      # The image's own HEALTHCHECK route: answers 200 without an account
      # and goes through the Go API, not only through the embedded static
      # files (`/` would).
      hc_path = "/api/v1/status"
    }
  }
}

output "uptime_backup_homebox_url" {
  description = "HOMEBOX - URL pour envoyer les heartbeats push"
  value       = local.backup_push_urls["homebox"]
  sensitive   = true
}
