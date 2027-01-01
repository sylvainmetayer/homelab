# Resource, target and monitors: local.websites (websites.tf).
locals {
  monica_crm_website = {
    name      = "Monica"
    subdomain = "crm"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "monica-crm"
    backup    = true

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Contacts"
      description = "CRM personnel (nouvelle instance)"
      icon        = "mdi-account-heart"
    }

    target = {
      site_id = pangolin_site.proxmox_docker.id
      ip      = "monica_crm"
      port    = 80
      # Laravel's health route: answers once the database does, without a
      # session (the root redirects to the login page).
      hc_path = "/up"
    }
  }
}

# The Android app, through a Pangolin client only. It knows nothing of the SSO
# wall (no custom header) and demands that Monica's OAuth issuer be the very
# address typed in, hence a private resource on the public hostname: a device
# whose Pangolin client is connected reaches the container straight, everyone
# else keeps the public resource and its SSO. Monica's own login stays.
# No binding: Admin only. Certificate: the zone's wildcard, like the public one.
resource "pangolin_site_resource" "monica_crm" {
  site_ids         = [pangolin_site.proxmox_docker.id]
  name             = "Monica (appli)"
  mode             = "http"
  domain_id        = local.monica_crm_website.domain_id
  subdomain        = local.monica_crm_website.subdomain
  destination      = local.monica_crm_website.target.ip
  scheme           = "http"
  destination_port = local.monica_crm_website.target.port
  disable_icmp     = true
  tcp_port_range   = "443,80"
  auth_daemon_mode = "site"
  pam_mode         = "passthrough"
  ssl              = true
  enabled          = true
}

# MCP server, driven by hosted assistants (Claude.ai and its mobile app) from
# their own servers, in the US: the catch-all `DROP COUNTRY ALL` (rules.tf)
# drops them before any authentication runs. Same two treatments as TREK
# (website_trek.tf), read off the Monica sources at the commit of the pinned
# image (routes/ai.php, config/passport.php, AppServiceProvider; laravel/mcp
# v1.3.0, src/Server/Registrar.php, oauthRoutes), all exact paths, no wildcard.
#
# 1. `/mcp` itself: PASS, not ACCEPT. The country rules are skipped but
#    Pangolin's authentication stays: an SSO session, or one of the access
#    tokens below, as headers or in the URL (`?p_token=<id>.<token>`, for
#    Claude.ai, which takes no custom header). Monica then demands its own
#    bearer on top (auth:sanctum,api: an API key or an OAuth token carrying the
#    `mcp:use` scope, EnsureMcpConnectionIsAccepted).
#
# 2. OAuth's public surface, ACCEPT, through local.path_bypasses (rules.tf):
#    what the assistant's server calls with neither session nor token, since it
#    builds those URLs from the discovery documents.
#    - Discovery: static JSON (issuer, endpoints, scope).
#    - `/oauth/register`: dynamic client registration. Unlike TREK, Monica has
#      no screen to create a client beforehand, so Claude.ai must register
#      itself. It only writes a client row (throttled 10 a minute by Monica):
#      a client gets nothing until a signed-in person allows it on the consent
#      page, which stays behind the SSO.
#    - `/oauth/token`: code exchange (PKCE) and refresh, server to server
#      (throttle `oauth`, 30 a minute per address).
#
# Deliberately not opened: /oauth/authorize (the consent page, in the person's
# own browser, which has the SSO session), /oauth/revoke, every other
# /.well-known/oauth-protected-resource/<path> the catch-all route would
# answer, and the whole of /api/v1. The Monica mobile apps, which
# sign in through /api/v1/status and /oauth, therefore need the private
# resource above; a script or
# Claude Code reaches the API from FR or DE with the access token's headers.
locals {
  monica_crm_mcp_public_paths = {
    # The first is the one Monica's 401 points to (WWW-Authenticate
    # resource_metadata); the others are where clients look next.
    "/.well-known/oauth-protected-resource/mcp"   = 2
    "/.well-known/oauth-protected-resource"       = 2
    "/.well-known/oauth-authorization-server"     = 2
    "/.well-known/oauth-authorization-server/mcp" = 2

    "/oauth/register" = 2
    "/oauth/token"    = 2
  }

  # Birthdays in the phone's calendar: Monica's CalDAV, which DAVx5 calls with
  # neither SSO session nor extra header. ACCEPT; every route of `/dav` demands
  # a Monica API key as Basic password (AuthenticateWithApiKeyOnBasicAuth, in
  # config/laravelsabre.php), and answers 401 otherwise. `/dav` is the
  # discovery, `principals` names the account's collections, `calendars` holds
  # the dates and the reminders, both read-only (ReadOnlyCalendar). `/dav/addressbooks` is not opened, which does
  # NOT protect the contacts from a stolen key: sabre resolves the hrefs of a
  # REPORT multiget and the Destination of a COPY anywhere under `/dav`, and the
  # events give the card addresses. Read from the sources, not tried live.
  monica_crm_calendar_paths = {
    "/dav"              = 2
    "/dav/principals/*" = 4
    "/dav/calendars/*"  = 4
  }
}

# Matches `/mcp` and `/mcp/` (Pangolin drops empty segments), nothing under it.
resource "pangolin_resource_rule" "monica_crm_mcp" {
  resource_id = pangolin_resource.website["monica_crm"].id
  action      = "PASS"
  match       = "PATH"
  value       = "/mcp"
  priority    = 3
  enabled     = true
}

# One token per client, so one is revoked without touching the others.
# `persist_session` left to Pangolin's default (false): see trek_mcp_clients.
#
# `openwebui`: read by the openwebui role (its backend calls the MCP by the
# public URL, each person signing in to Monica by OAuth).
#
# Read them with `tofu output -json monica_crm_mcp_client_access_tokens`.
resource "pangolin_resource_access_token" "monica_crm_mcp_clients" {
  for_each = toset(["claude-ai", "claude-code", "openwebui"])

  resource_id = pangolin_resource.website["monica_crm"].id
  title       = "${pangolin_resource.website["monica_crm"].name} MCP ${each.key}"
}

output "monica_crm_mcp_client_access_tokens" {
  description = "MONICA - Accès Pangolin au MCP : en-têtes, ou URL de connecteur (Claude.ai)"
  value = {
    for client, token in pangolin_resource_access_token.monica_crm_mcp_clients : client => {
      headers = {
        "P-Access-Token-Id" = tostring(token.id)
        "P-Access-Token"    = token.token
      }
      connector_url = "https://${pangolin_resource.website["monica_crm"].full_domain}/mcp?p_token=${token.id}.${token.token}"
    }
  }
  sensitive = true
}

output "uptime_backup_monica_crm_url" {
  description = "MONICA - URL pour envoyer les heartbeats push"
  value       = local.backup_push_urls["monica_crm"]
  sensitive   = true
}
