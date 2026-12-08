# Resource, target and monitors: local.websites (websites.tf).
#
# Open WebUI: chat interface for the household, its models served by Pangolin's
# AI Gateway (ai_gateway.tf, virtual key `openwebui`). Behind the SSO wall and
# the country rules like every resource, then Open WebUI's own login (Pocket
# ID, pocket_id.tf). No path opened; its API keys stay off (ENABLE_API_KEYS,
# off by default). The Android app Conduit passes the SSO wall with an access
# token (below).
locals {
  openwebui_website = {
    name      = "Open WebUI"
    subdomain = "openwebui"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "openwebui"
    backup    = true

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Divers"
      description = "Chat avec les modèles Claude, par la passerelle IA"
      icon        = "open-webui"
    }

    target = {
      site_id = pangolin_site.proxmox_docker.id
      ip      = "openwebui"
      port    = 8080
      # Answers 200 {"status": true} without an account, and 503 while the
      # app is still starting (migrations).
      hc_path = "/health"
    }
  }
}

# L'appli Android Conduit ne passe pas le mur SSO de Pangolin : elle envoie un
# jeton d'accès Pangolin dans ses en-têtes personnalisés (saisis à l'ajout du
# serveur : P-Access-Token-Id / P-Access-Token, v4.3.3), puis la connexion
# d'Open WebUI. Tout le reste de la ressource reste derrière le SSO et le
# filtre FR/DE. Un jeton par appareil, révocable seul. Lecture :
# `tofu output -json openwebui_client_access_tokens`.
#
# description et persist_session sont optionnels et calculés : déclarés, pour
# qu'un changement fait dans l'interface se voie au plan (AGENTS.md).
resource "pangolin_resource_access_token" "openwebui_clients" {
  for_each = toset(["android"])

  resource_id     = pangolin_resource.website["openwebui"].id
  title           = "${pangolin_resource.website["openwebui"].name} ${each.key}"
  description     = "Appli Conduit (${each.key}), en-têtes personnalisés"
  persist_session = false
}

output "openwebui_client_access_tokens" {
  description = "OPEN WEBUI - En-têtes Pangolin des clients (appli Conduit)"
  value = {
    for client, token in pangolin_resource_access_token.openwebui_clients : client => {
      "P-Access-Token-Id" = tostring(token.id)
      "P-Access-Token"    = token.token
    }
  }
  sensitive = true
}

output "uptime_backup_openwebui_url" {
  description = "OPEN WEBUI - URL pour envoyer les heartbeats push"
  value       = local.backup_push_urls["openwebui"]
  sensitive   = true
}
