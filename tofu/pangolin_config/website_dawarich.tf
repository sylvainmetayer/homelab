# Resource, target and monitors: local.websites (websites.tf).
locals {
  dawarich_website = {
    name      = "Dawarich"
    subdomain = "tracks"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "dawarich"
    backup    = true

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Vie perso"
      description = "Historique de localisation"
      icon        = "mdi-map-marker-path"
    }

    target = {
      site_id = pangolin_site.proxmox_docker.id
      ip      = "dawarich-app"
      port    = 3000
      hc_path = "/api/v1/health"
    }
  }
}

# Created by hand in the Pangolin UI and declared here so LIVE and code agree.
# Same pattern as `pangolin_resource_rule.immich_home_ip`: the home connection
# is allowed in by IP regardless of the geo rules.
# Priority 9 for the same reason (see there).
resource "pangolin_resource_rule" "dawarich_home_ip" {
  resource_id = pangolin_resource.website["dawarich"].id
  action      = "ACCEPT"
  match       = "IP"
  value       = local.home_ip
  priority    = 9
  enabled     = true
}

# Public share links, opened worldwide without SSO through
# local.path_bypasses (rules.tf). Read off the version recorded in
# path_bypass_images.json (config/routes.rb, app/controllers/shared/*,
# app/controllers/api/v1/shared/*):
#
# - Shared links (trip, track, timeline, live map), `/s/<uuid>`: random UUID,
#   expiry, revocation, optional magic phrase (POST /s/<uuid>/unlock sets an
#   encrypted cookie). Family-only links require a logged-in user anyway.
#   Their viewer calls /api/v1/shared/<uuid>/{trip,points,route,photos,...},
#   and a live link opens the ActionCable socket on /cable, which accepts a
#   connection without a session only for a valid live share
#   (app/channels/application_cable/connection.rb). It also accepts the
#   logged-in user's Rails session cookie, and so does
#   /api/v1/maps/hexagons an API key: whoever holds one of those now reaches
#   these two endpoints from any country without the SSO in front. Both are
#   already full credentials for the account, and only these two endpoints
#   answer them without the SSO - the rest of the app and of /api/v1 stays
#   behind it.
# - Shared month stats, achievements and yearly digest, `/shared/...`: their
#   `sharing_uuid` plus `public_accessible?`. The month page draws its map from
#   /api/v1/maps/hexagons, which skips the API key only when a sharing uuid is
#   given (hexagons_controller.rb).
#
# Rails serves its own static files; map tiles come from an external host.
# Not opened: the ingestion APIs (Overland, OwnTracks... - they get in from
# home through dawarich_home_ip), the rest of /api/v1 (auth/login, register,
# users/exist) and family invitations (they need an account).
locals {
  dawarich_share_paths = {
    "/s/*"                  = 4
    "/api/v1/shared/*"      = 4
    "/cable"                = 4
    "/shared/*"             = 4
    "/api/v1/maps/hexagons" = 4
    "/assets/*"             = 4
    "/maps_maplibre/*"      = 4
    "/site.webmanifest"     = 4
    "/favicon.ico"          = 4
  }
}

output "uptime_backup_dawarich_url" {
  description = "DAWARICH - URL pour envoyer les heartbeats push"
  value       = local.backup_push_urls["dawarich"]
  sensitive   = true
}

# The visited countries of the /pays/ page of sylvain.dev, fetched by its build
# on Cloudflare, which is not in FR or DE: a PASS on this one route skips the
# country rules but keeps Pangolin's authentication, here the token below.
# Exact path, no wildcard.
#
# What this opens, beyond the route: Dawarich's API key (SOPS
# `SITE_DAWARICH_API_KEY`) has no scope, it is the account's full credentials,
# and a Pangolin access token covers the whole resource, not one path. From
# outside FR and DE the pair reaches this route only; from FR or DE it reaches
# the whole API, location history included. Both then live in Cloudflare's
# production variables: whoever reads them there reads the history.
resource "pangolin_resource_rule" "dawarich_site_countries" {
  resource_id = pangolin_resource.website["dawarich"].id
  action      = "PASS"
  match       = "PATH"
  value       = "/api/v1/countries/visited"
  priority    = 3
  enabled     = true
}

resource "pangolin_resource_access_token" "dawarich_site_build" {
  resource_id = pangolin_resource.website["dawarich"].id
  title       = "${pangolin_resource.website["dawarich"].name} site build"
}

output "dawarich_site_build_access_token" {
  description = "DAWARICH - En-têtes Pangolin du build de sylvain.dev (pays visités)"
  value = {
    "P-Access-Token-Id" = tostring(pangolin_resource_access_token.dawarich_site_build.id)
    "P-Access-Token"    = pangolin_resource_access_token.dawarich_site_build.token
  }
  sensitive = true
}
