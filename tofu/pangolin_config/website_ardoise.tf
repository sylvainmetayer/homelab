# Resource, target and monitors: local.websites (websites.tf).
#
# Ardoise: the household's shared expenses (projects, balances, who owes
# whom), our own Go server (repository sylvainmetayer/ardoise,
# tofu/github/repository_ardoise.tf) that replaces Nextcloud Cospend and
# answers its API, so that the Android app MoneyBuster keeps working. The web
# pages sit behind the SSO and trust Pangolin's Remote-User header, like
# Grocy (ansible/roles/ardoise): they have no login form of their own.
locals {
  ardoise_website = {
    name      = "Ardoise"
    subdomain = "ardoise"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "ardoise"
    backup    = true
    # Every web page needs Remote-User, and a probe carries none: /status.php
    # (the server detection MoneyBuster starts with) answers without account
    # and without touching the database.
    monitor_path = "/status.php"

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Vie perso"
      description = "Dépenses partagées, soldes et remboursements"
      icon        = "mdi-cash-multiple"
    }

    target = {
      site_id = pangolin_site.proxmox_docker.id
      ip      = "ardoise" # container_name, ansible/roles/ardoise
      port    = 8080
      hc_path = "/status.php"
    }
  }
}

# Two kinds of clients have no Pangolin session: these ACCEPTs, made by
# local.path_bypasses (rules.tf), sit in the 2 - 9 band in front of the
# country rules and skip the SSO wall. Each path is one Ardoise's own router
# declares (compat.go and web.go of the repository): the image is ours, so no
# entry in path_bypass_images.json, a new route under these prefixes is
# reviewed where it is written.
#
# None of these routes reads Remote-User: an ACCEPTed request cannot borrow a
# household account by sending the header itself. Go's ServeMux answers a path
# holding `..` or `//` with a redirect to the cleaned path, never the page.
#
# Deliberately not opened: /projets, /p/*, /compte, /langue and the rest of
# the web pages, which only know the person through the SSO; and
# /index.php/login/flow, the page MoneyBuster opens to sign in, which creates
# an app password for the person the SSO names.
locals {
  # MoneyBuster (Android), which speaks Cospend's API: server detection, then
  # every call with HTTP Basic, the account name and an app password created
  # on /compte (stored hashed; 10 wrong passwords lock the address out for ten
  # minutes). A guest project of the app goes through the same prefix
  # (/public/projects/<token>/<password>) with a guest link's token.
  ardoise_client_paths = {
    "/status.php"                      = 2
    "/ocs/v2.php/cloud/capabilities"   = 2
    "/ocs/v2.php/apps/cospend/*"       = 2
    "/index.php/apps/cospend/api/ping" = 2
    # MoneyBuster asks Nextcloud for the avatar of every person tied to an
    # account, right after a sync. Ardoise has none and answers 404, which the
    # app takes silently; behind the wall it got Pangolin's login page instead,
    # decoded it as a picture and crashed in a loop (2026-12-10).
    "/index.php/avatar/*" = 2
    # Cospend's old public API, outside OCS: what MoneyBuster calls for a
    # project joined by link or QR code when it does not know the server's
    # Cospend version (no account, or an account on another server). Same
    # handlers and rights as /ocs/.../public/projects/<token>/<password>; the
    # list of expenses goes through apiv2, the one route of it Ardoise serves
    # (GET .../<token>/<password>/bills), hence the narrower pattern.
    "/index.php/apps/cospend/api/projects/*"         = 2
    "/index.php/apps/cospend/apiv2/projects/*/bills" = 2
  }

  # Guest links, one per person, sent by message: /i/<token> and the pages
  # under it (expenses, balances, entry form, statistics). The token is 128
  # random bits and the link's only secret; a guest reads and adds expenses
  # at most, never people, sharing or settings, and unknown tokens are rate
  # limited per address. /static/* holds the stylesheets, fonts and icons the
  # pages load, the same bytes for every Ardoise install.
  ardoise_guest_paths = {
    "/i/*"      = 3
    "/static/*" = 3
  }

  # Ardoise's own API, for its Android app (api_v1*.go, api/openapi.yaml of the
  # repository): the app has no Pangolin session. Every route asks for a
  # Bearer token (an app password, stored hashed, or the token of a guest link
  # without password, capped at entering expenses), unknown tokens being rate
  # limited per address, except two: GET /api/v1/auth, which only names the
  # OIDC issuer and client below, and POST /api/v1/auth/oidc, which redeems a
  # PKCE authorization code at Pocket ID (pocketid_client.ardoise_android,
  # group `ardoise` only) and returns an app password for that person; a
  # refused code counts as a failed try. The token travels in a header, never
  # in the path.
  ardoise_api_paths = {
    "/api/v1/*" = 4
  }
}

# Any path holding a backslash is dropped before the ACCEPTs above: see
# pangolin_resource_rule.backslash_guard in rules.tf, which covers every
# resource with a path rule.

output "uptime_backup_ardoise_url" {
  description = "ARDOISE - URL pour envoyer les heartbeats push"
  value       = local.backup_push_urls["ardoise"]
  sensitive   = true
}
