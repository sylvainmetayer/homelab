# Resource, target and monitors: local.websites (websites.tf).
#
# Open WebUI: chat interface for the household, its models served by Pangolin's
# AI Gateway (ai_gateway.tf, virtual key `openwebui`). Behind the SSO wall and
# the country rules like every resource, then Open WebUI's own login (Pocket
# ID, pocket_id.tf). Its API keys stay off (ENABLE_API_KEYS, off by default).
# The Android app Conduit passes the SSO wall with an access token (below).
#
# One thing answers without SSO, from any country: a conversation shared with
# anyone, account or not (the `anyone` audience of the share dialog, permission
# sharing.open_chats, admins always; link /s/<share id>), through
# local.openwebui_share_paths (ACCEPTs of local.path_bypasses, rules.tf). Each
# path is one the page /s/<id> requests without a session, read off the Open
# WebUI v0.14.3 sources (src/routes/+layout.svelte, src/routes/s/[id],
# src/app.html, src/app.css, backend routers/chats.py and main.py); a bump of
# the image is never automerged (path_bypass_images.json): they are read
# again before the manual merge. Open WebUI's own authorisation still applies
# behind every one: a share that is not open to anyone answers 401 without an
# Open WebUI token, and the page then leaves for /auth, behind the SSO.
#
# Deliberately not opened:
# - /ws/* (socket.io): the page starts it but reads nothing from it without
#   an account; its retries are redirected to the SSO.
# - /api/v1/files/*, /api/v1/users/*/profile/image and
#   /api/v1/models/model/profile/image: every route there demands a verified
#   account (get_verified_user), so an attached file or an avatar of a shared
#   conversation would answer 401 anyway. Not a Pangolin matter.
# - /auth, /api/v1/auths/*, /oauth/*: no login from outside the SSO. Since
#   v0.14.2 the page first asks /api/v1/auths/sessions/refresh/browser whether
#   a session exists; redirected to the SSO, that call fails, the page catches
#   it and goes on without an account.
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

locals {
  openwebui_share_paths = {
    # The shared conversation's page: index.html, the whole SPA shell, the
    # same bytes for every path. One segment holding a dash (the share id is
    # a UUID), so /s itself and anything deeper stay behind the SSO.
    "/s/*-*" = 2

    # What the shell loads: the SvelteKit build output (JS, CSS, locale
    # chunks), the image's static files (favicons, loader.js, custom.css),
    # the fonts of app.css and the PWA manifest. Same bytes for every Open
    # WebUI v0.14.3 install, no user data.
    "/_app/*"        = 3
    "/static/*"      = 3
    "/assets/*"      = 3
    "/manifest.json" = 3

    # The layout's first call; without it the page leaves for /error. Without
    # a token: the instance's name and version, the login methods (Pocket ID,
    # the password form) and feature switches, no user count.
    "/api/config" = 4

    # The conversation itself (GET /api/v1/chats/share/{share_id}): answered
    # without a token only when the share is granted to anyone
    # (is_open_shared_chat), 401 otherwise. One segment holding a dash, never
    # a bare `*`: it would also match DELETE /api/v1/chats/share/all and
    # /api/v1/chats/share itself (both demand an account, but need not be
    # reachable from outside the SSO).
    "/api/v1/chats/share/*-*" = 5
  }
}

# Any path holding a backslash is dropped before the ACCEPTs above: see
# pangolin_resource_rule.backslash_guard in rules.tf.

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
