# Resource, target and monitors: local.websites (websites.tf).
#
# ntfy: push notifications of the homelab (role ntfy, Pangolin VM since ADR
# 0037: a power or Internet cut at home no longer takes the notifications
# down with it). The web interface stays behind the SSO, then ntfy's own
# login; the phone apps and the publishers get through the paths below, with
# ntfy's own credentials.
locals {
  ntfy_website = {
    name      = "ntfy"
    subdomain = "ntfy"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "ntfy"
    backup    = true

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Administration"
      description = "Notifications push du homelab"
      icon        = "ntfy"
      # The web app (web-root: /app, role ntfy): `/` itself is a path
      # ACCEPT below and answers 404 to a GET.
      path = "/app"
    }

    # `/` answers 404 to a GET (web-root: /app): the inverted-keyword monitor
    # probes the health route instead, through the same access token.
    monitor_path = "/v1/health"

    # On the Pangolin server itself: the instance's own `local` site
    # (nodes.tf), no Newt in between. Pangolin's Traefik reaches the container
    # by name on the `pangolin` Docker network the role joins
    # (server/lib/traefik/loadBalancer.ts: a local site's target is served as
    # http://<ip>:<port>, as written here). No Pangolin probe on a local site
    # (websites.tf, hc_enabled): hc_path is kept for the day the target goes
    # back behind a Newt (drill-check.py no longer lists ntfy: the drill copy
    # of the docker VM does not run it).
    target = {
      site_id = pangolin_site.pangolin.id
      ip      = "ntfy"
      port    = 8080
      # Answers {"healthy":true} without an account, deny-all or not.
      hc_path = "/v1/health"
    }
  }

  # The topics the producers publish to, one each (ntfy_publishers in
  # ansible/roles/ntfy/defaults/main.yml, compared by the
  # `ntfy_topics_match_the_role` test). Sylvain reads all of them.
  # Removing one: the files to touch and the targeted apply are listed in
  # ansible/roles/ntfy/README.md.
  ntfy_publish_topics = ["uptime-kuma", "scripts", "github", "canary", "healthlog", "mediamanager", "guestroll", "ardoise", "fraicheur"]
}

# The phone apps (Android, iOS) and the publishers (Uptime Kuma, scripts,
# github, HealthLog, MediaManager, Guestroll, Ardoise, Fraicheur, and Canarytokens.org's webhook on canary) talk to ntfy from wherever they are and cannot pass the SSO wall:
# none of them holds a Pangolin session. ACCEPT through local.path_bypasses
# (rules.tf), from any country like every path ACCEPT. Every route below runs
# ntfy's own authorization first: auth-default-access is deny-all, so nothing
# answers without a declared account (Basic, the phone) or token (Bearer, the
# publishers), and each producer token only writes its own topic (role ntfy).
# Read off the ntfy v2.34.0 sources (the image has moved to v2.37.2 since, the
# handlers were not read again) (server/server.go, handleInternal and the
# path regexes above it) and the clients that call them:
#
# - `/`: publishing as JSON, the topic in the body (POST/PUT /, handlePublish
#   then the topic's write check). Uptime Kuma's ntfy provider posts there,
#   always (server/notification-providers/ntfy.js: axios.post(ntfyserverurl)),
#   and so does HealthLog (src/lib/notifications/senders/ntfy.ts).
#   Exact path: Pangolin's matcher (server/lib/pathMatch.ts) gives `/` no
#   segment, so it matches the root and nothing under it. A GET / answers
#   404: the web app is moved to /app (web-root, role ntfy), behind the SSO,
#   so that a browser without a Pangolin session is sent to the SSO login
#   rather than served an HTML shell whose /static/* it cannot load.
# - `/<topic>`, for each of local.ntfy_publish_topics: publishing to one
#   topic (POST/PUT, topicPathRegex): curl in the scripts and the
#   workflows, and the app's own "publish"
#   (ApiService.publish). Exact topic paths, not a `/*`: a bare `*` segment
#   matches every path of the server. A GET there only serves the web app's
#   HTML shell (handleTopic), or `{"unifiedpush":{"version":1}}` with ?up=1.
# - `/*/json`: the subscription stream and the poll (`?poll=1`) that the apps
#   run on a poll_request relayed by ntfy.sh (Android ApiService.poll and
#   subscribe, iOS ApiService.poll). `/*/ws`: the Android WebSocket
#   connection (WsConnection, instant delivery). `/*/auth`: the login check
#   when an account is added to the app (topicUrlAuth, iOS topicAuthUrl).
#   The middle `*` because the Android app joins several topics with commas
#   in one segment (`/a,b/ws`); in Pangolin a bare `*` segment also matches
#   zero or several segments, but ntfy's regexes take exactly one topic list
#   segment and answer 404 otherwise. Each one runs authorizeTopicRead on
#   every topic of the list.
#
# Not opened: the web app and its API (/static/*, /v1/config, /v1/account*,
# /v1/webpush: only used by the browser, under the SSO session), the
# server-side SSE and raw streams (/*/sse, /*/raw: no app nor publisher of
# this homelab uses them), message updates and deletion (/<topic>/<id>...),
# /file/* (attachments are disabled), /v1/health (the container's own
# healthcheck, from inside, and the Uptime Kuma monitor, monitor_path,
# through the healthcheck access token),
# /metrics (disabled), /_matrix/* (no Matrix
# gateway here), and the admin routes (/v1/users*, /v1/version).
locals {
  ntfy_client_paths = merge(
    {
      "/"       = 2
      "/*/json" = 2
      "/*/ws"   = 2
      "/*/auth" = 2
    },
    { for topic in local.ntfy_publish_topics : "/${topic}" => 2 },
  )
}

# Uptime Kuma's ntfy channel, publishing to the uptime-kuma topic with that
# producer's write-only token. One of the two alerts of every monitor, next
# to Telegram (local.alert_notification_ids, notifications.tf). Not the
# default: a monitor made by hand in the UI gets no channel unless picked.
#
# The token is the key ntfy_uptime_kuma_token of the root secrets/secrets.sops.yaml:
# pangolin.yaml reads it back from this state (output ntfy_uptime_kuma_token)
# and declares it in ntfy, so it is written in one place only.
#
# Provider 0.5.0 at least: 0.4.0 sent neither access_token nor any credential
# (breml/terraform-provider-uptimekuma#389, fixed by #390) and did not read it
# back, so the channel was created without its token and the plan stayed
# empty; with ntfy's deny-all, every Uptime Kuma message to this topic was
# refused, Telegram alone paging. 0.5.0 reads the token back: its first plan
# (2026-11-01) showed `+ access_token`, the proof the live channel had none.
resource "uptimekuma_notification_ntfy" "ntfy" {
  name = "ntfy"

  server_url            = "https://ntfy.sylvain.cloud"
  topic                 = "uptime-kuma"
  authentication_method = "accessToken"
  access_token          = local.ntfy_uptime_kuma_token
  # Down: 5, as before (Uptime Kuma added 1 to a priority of 4). Everything
  # else: 2 (low), no sound. That is the recovery, but also the certificate and
  # domain expiry notices: Telegram rings for the monitors that keep it.
  priority      = 2
  priority_down = 5

  # The first line of the message goes in the title, as ntfy shows it in bold.
  use_template   = true
  custom_title   = "{% capture texte %}${local.alert_message.ntfy}{% endcapture %}{{ texte | split: \"\n\" | first }}"
  custom_message = "{% capture texte %}${local.alert_message.ntfy}{% endcapture %}{% assign lignes = texte | split: \"\n\" %}{% if lignes.size > 1 %}{{ lignes | slice: 1, lignes.size | join: \"\n\" }}{% else %}{{ texte }}{% endif %}"

  # Optional+computed: pinned, as on uptimekuma_notification_telegram.supervision.
  is_default     = false
  apply_existing = false
}

output "uptime_backup_ntfy_url" {
  description = "NTFY - URL pour envoyer les heartbeats push"
  value       = local.backup_push_urls["ntfy"]
  sensitive   = true
}

# Read by pangolin.yaml (role ntfy, producer uptime-kuma).
output "ntfy_uptime_kuma_token" {
  description = "NTFY - Jeton d'accès du producteur uptime-kuma (écriture seule sur son topic)"
  value       = local.ntfy_uptime_kuma_token
  sensitive   = true
}
