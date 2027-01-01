# Resource, target and monitors: local.websites (websites.tf).
#
# Health data: behind the SSO wall and the country rules like every resource,
# then HealthLog's own login. Paths open without the SSO: the Withings
# notifications (healthlog_withings_webhook_paths below), the four routes of
# the Android sync app (healthlog_android_sync_paths), the answer buttons of
# the mood reminder (healthlog_notification_action_paths) and the MCP's OAuth
# surface (healthlog_mcp_public_paths, end of file); `/mcp` itself is a PASS
# with access tokens for the assistants. No token for people
# (ansible/roles/healthlog/README.md, « Accès », « Connecteur MCP »):
#
# - Withings OAuth callback (/api/withings/callback): a top-level GET
#   redirect from withings.com in the user's own browser, which carries the
#   Pangolin session cookie (SameSite=Lax, server/auth/sessions/resource.ts of
#   Pangolin 1.25.3), so it passes the SSO like any other page. Not opened.
# - Phone: the PWA in the mobile browser logs in through the SSO like the
#   desktop one; a `?p_token=` link would only set the same session cookie
#   (HealthLog's manifest start_url drops the query), so no access token.

locals {
  healthlog_website = {
    name      = "HealthLog"
    subdomain = "sante"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "healthlog"
    backup    = true
    # `/` redirects to the login page (src/proxy.ts): the page it lands on,
    # one request per probe instead of two.
    monitor_path = "/auth/login"

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      title       = "Santé"
      group       = "Vie perso"
      description = "Poids, tension, sommeil, bilans (HealthLog)"
      icon        = "mdi-heart-pulse"
    }

    target = {
      site_id = pangolin_site.proxmox_docker.id
      ip      = "healthlog"
      port    = 3000
      hc_path = "/api/health"
    }
  }
}

output "uptime_backup_healthlog_url" {
  description = "HEALTHLOG - URL pour envoyer les heartbeats push"
  value       = local.backup_push_urls["healthlog"]
  sensitive   = true
}

# Withings notifications, server to server from Withings' own servers, so
# from anywhere and without any session: an ACCEPT made by
# local.path_bypasses (rules.tf), in the 2 - 9 band in front of the country
# rules. Read off the HealthLog 1.46.5 sources:
# src/app/api/withings/webhook/[token]/route.ts and src/lib/withings/sync.ts
# (getWithingsWebhookCallbackUrl, the URL handed to Withings' Notify.subscribe).
#
# - URL: /api/withings/webhook/<WITHINGS_WEBHOOK_SECRET>, the secret a
#   sha256 of backup_passphrase (64 hex characters, role defaults), compared
#   in constant time by every verb; 401 without it. Withings signs nothing
#   and sends no header, the secret in the path is the only check.
# - HEAD and GET: Withings' verification of the URL when HealthLog
#   subscribes (at the OAuth callback, then retried hourly with a backoff):
#   200 or 401, nothing else. POST: the notification itself (user id,
#   category, time range); HealthLog then fetches the readings from the
#   Withings API with the stored token, the body is never trusted as data.
#   All three share one rate limit (applyWebhookRateLimit).
#
# The segment glob `**` matches exactly one non-empty segment
# (server/lib/pathMatch.ts, Pangolin 1.25.3: only a bare `*` segment spans
# zero or more segments, a segment holding a `*` is a glob on one segment;
# `?` is refused by the rule validator). So the rule never matches
# /api/withings/webhook itself (HealthLog's legacy `?secret=` route), nor
# anything deeper, nor /api/withings/callback, /connect, /credentials,
# /disconnect, /status or /sync, which stay behind the SSO. `..`, `%2e%2e`
# and `%2F` are resolved before matching; a backslash is dropped first by
# the backslash guard (rules.tf).
locals {
  healthlog_withings_webhook_paths = {
    "/api/withings/webhook/**" = 2
  }
}

# HealthLog Sync, the Android app that sends Health Connect data
# (MBombeck/healthlog-android-sync). It has no Pangolin session and no setting
# for extra headers, and it calls these four URLs and nothing else
# (HealthLogApi.kt, v0.5.1). Read off the HealthLog v1.50.3 sources:
#
# - /api/version: public in HealthLog too, build version and feature list. The
#   app reads it before pairing; Pangolin's 401 there stopped it.
# - /api/health-connect/pair: the one-time code of the settings page is the
#   credential (128 random bits, 10 minutes, single use, read from the body,
#   10 tries per IP per 15 minutes). It returns the device's token.
# - /api/health-connect/state and /batch: that Bearer token only, scope
#   health-connect:write, bound to the device (requirePairedDevice; a cookie
#   session or any other token gets a 403). It reads no health data beyond the
#   date of the newest reading per type.
#
# Exact paths: /api/health-connect/pairing, which makes the code, stays behind
# the SSO.
locals {
  healthlog_android_sync_paths = {
    "/api/version"              = 2
    "/api/health-connect/pair"  = 2
    "/api/health-connect/state" = 2
    "/api/health-connect/batch" = 2
  }
}

# Answer buttons of the mood reminder: ntfy's `http` action, a POST from the
# phone's ntfy app to /api/notifications/action/<token>, with no session and no
# header. Read off the HealthLog v1.50.3 sources (the route, action-token.ts,
# action-nonce.ts). The token is the only credential: HMAC-SHA256 over user,
# answer, expiry and nonce, compared in constant time, good for 6 hours and one
# answer per reminder. It writes one mood entry and reads nothing. Forged tokens
# are rate limited per address, real ones per account; POST only.
#
# `**` is one non-empty segment, as for Withings above.
locals {
  healthlog_notification_action_paths = {
    "/api/notifications/action/**" = 2
  }
}

# MCP server (HealthLog's `mcp` module, a per-account switch in Settings →
# Modules, off by default: /mcp answers 404 until it is on), driven by
# Claude.ai from its own servers, in the US, and by Open WebUI. Same two
# treatments as Monica (website_monica_crm.tf), read off the HealthLog
# v1.49.0 sources: src/app/mcp/route.ts, src/app/.well-known/*,
# src/app/api/mcp/oauth/*, src/lib/mcp/oauth/{config,metadata}.ts.
#
# 1. `/mcp` itself: PASS, not ACCEPT. The country rules are skipped but
#    Pangolin's authentication stays: an SSO session or one of the access
#    tokens below (`?p_token=<id>.<token>` in the URL, Claude.ai takes no
#    custom header). HealthLog then demands its own Bearer `hlk_` (OAuth,
#    scopes health:read and health:write, which only adds measurements;
#    60 minutes, refresh rotated), bound to /mcp and refused on every REST
#    route; admin is cookie-only, unreachable here.
#
# 2. OAuth's public surface, ACCEPT, through local.path_bypasses (rules.tf),
#    called server to server with neither session nor token:
#    - Discovery: static JSON, 404 while APP_URL is unset. HealthLog serves
#      only the root documents; the `/mcp`-suffixed forms (RFC 9728/8414 path
#      insertion, which some clients probe first) are opened too, so that
#      HealthLog answers them itself (a 307 to its own /auth/login, no
#      JSON) and the client falls back to the root, instead of Pangolin
#      redirecting it to the SSO login page.
#    - `/api/mcp/oauth/register`: dynamic registration, stateless (the
#      client_id is a signed artifact carrying its redirect URIs, no row
#      written), rate limited per client IP (checkAuthSurfaceRateLimit; the
#      real IP through TRUST_PROXY_HOPS=1, healthlog role env). Claude.ai
#      prefers a client-id metadata document, which HealthLog fetches itself.
#    These answer whatever the per-account `mcp` module says (only the
#    global API switch and APP_URL gate them); only /mcp is module-gated.
#    - `/api/mcp/oauth/token`: code exchange (PKCE S256, single use, audience
#      bound to <APP_URL>/mcp, client bound) and refresh.
#
# Deliberately not opened: /api/mcp/oauth/authorize (the consent page, in the
# person's own browser, which has the SSO session), /api/mcp/tokens and
# /api/mcp/connections (the settings page's API), the rest of /api.
locals {
  healthlog_mcp_public_paths = {
    # The first is the one HealthLog's 401 points to (WWW-Authenticate
    # resource_metadata); the second names the endpoints below.
    "/.well-known/oauth-protected-resource"       = 2
    "/.well-known/oauth-authorization-server"     = 2
    "/.well-known/oauth-protected-resource/mcp"   = 2
    "/.well-known/oauth-authorization-server/mcp" = 2

    "/api/mcp/oauth/register" = 2
    "/api/mcp/oauth/token"    = 2
  }
}

# Matches `/mcp` and `/mcp/` (Pangolin drops empty segments), nothing under it.
resource "pangolin_resource_rule" "healthlog_mcp" {
  resource_id = pangolin_resource.website["healthlog"].id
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
# public URL, Sylvain signing in to HealthLog by OAuth).
#
# Read them with `tofu output -json healthlog_mcp_client_access_tokens`.
resource "pangolin_resource_access_token" "healthlog_mcp_clients" {
  for_each = toset(["claude-ai", "openwebui"])

  resource_id = pangolin_resource.website["healthlog"].id
  title       = "${pangolin_resource.website["healthlog"].name} MCP ${each.key}"
}

output "healthlog_mcp_client_access_tokens" {
  description = "HEALTHLOG - Accès Pangolin au MCP : en-têtes, ou URL de connecteur (Claude.ai)"
  value = {
    for client, token in pangolin_resource_access_token.healthlog_mcp_clients : client => {
      headers = {
        "P-Access-Token-Id" = tostring(token.id)
        "P-Access-Token"    = token.token
      }
      connector_url = "https://${pangolin_resource.website["healthlog"].full_domain}/mcp?p_token=${token.id}.${token.token}"
    }
  }
  sensitive = true
}
