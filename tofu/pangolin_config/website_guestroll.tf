# Resource, target and monitors: local.websites (websites.tf).
#
# On the demo-planning VPS (site demo-planning, ADR 0039), next to the public
# Flip Planning demo: a busy event takes nothing from the home VM nor from
# production on flip. /api/health is the image's own HEALTHCHECK route: 200
# without an account, 503 when the database cannot be read.
locals {
  guestroll_website = {
    name      = "Guestroll"
    subdomain = "guestroll"
    domain_id = local.domain_ids["sylvain.cloud"]
    role      = "guestroll"
    backup    = true

    # Its link on Homepage (homepage_links output, website_homepage.tf).
    homepage = {
      group       = "Photos et médias"
      description = "Photos d'événement envoyées par les invités (QR code)"
      icon        = "mdi-qrcode-scan"
    }

    target = {
      site_id = pangolin_site.demo_planning.id
      ip      = "guestroll"
      port    = 3000
      hc_path = "/api/health"
    }
  }
}

# The guests of an event have no account anywhere: they scan the event's QR
# code (https://guestroll.sylvain.cloud/e/<slug>), often from a phone abroad,
# and later open the gallery link the organiser sends them (/g/<token>). These
# ACCEPTs, made by local.path_bypasses (rules.tf), sit in the 2 - 9 band in
# front of the country rules and skip the SSO wall. Each path is one the guest,
# gallery and unsubscribe pages actually request, read off the Guestroll v0.6.2 sources (unchanged through v1.1.0, reread on 28/12)
# (src/app, src/proxy.ts, src/components/guest, src/lib/policy.ts).
#
# What protects the content behind them is Guestroll itself:
# - the slug ends with 8 random characters over 31 symbols (~40 bits,
#   src/lib/security/ids.ts) and is the key to the event; « rotate » in the
#   admin gives the event a new one, and an event can also ask for an access
#   code (rate-limited per address);
# - a photo, a video or a voice note only leaves through /api/media and
#   /api/messages, which re-check the viewer's cookie (guest of that event,
#   active gallery link, admin) on every request and answer 404 otherwise;
# - every write under /api/e/* checks the Origin header and is rate-limited.
#
# Deliberately not opened:
# - /admin and /api/admin/* (login, OIDC callback, invitations, QR and album
#   exports): the household goes through the SSO wall first, then signs in to
#   Guestroll (Pocket ID, or the local owner account).
# - / (a page for whoever runs the instance), /api/health, /api/metrics (404
#   without METRICS_TOKEN, which the role never sets).
# - the PWA manifest and /icons/*: the guest page works without them.
locals {
  guestroll_guest_paths = {
    # The guest page of an event (join, camera, own uploads, guestbook), its
    # photo booth page (/e/<slug>/booth?key=..., refused without the event's
    # booth key) and its social preview image (/e/<slug>/opengraph-image, the
    # event's name on a card, fetched by the messaging app the link is sent
    # through). An unknown slug answers 404.
    "/e/*" = 2

    # A gallery link (Admin, event, Share): the token is the link's secret,
    # optionally with a password; revoked or expired, it answers 404.
    "/g/*" = 2

    # What the guest page calls: join, unlock (access code), guest name,
    # contact, logo, photos (list, upload, delete of one's own), messages,
    # booth set-up. All keyed by the slug.
    "/api/e/*" = 3

    # What the gallery page calls: unlock, photos, messages, the zip archive
    # (when the link allows downloads). All keyed by the token.
    "/api/g/*" = 3

    # The only way a photo or a video leaves the server; access re-checked on
    # every request (canViewPhoto), same 404 for « unknown » and « not yours ».
    "/api/media/*" = 4

    # Same for a guestbook voice note (canViewMessage). The only route under
    # /api/messages.
    "/api/messages/*/audio" = 4

    # The "delete my email address" link at the foot of the souvenir album
    # mail (the gallery mail has none): a page with one button (opening it deletes
    # nothing) and the POST behind it. The token is the contact's id signed
    # with SESSION_SECRET (HMAC, 192 bits, src/lib/contacts.ts), and only ever
    # removes that one address from that one event.
    "/unsubscribe/*"     = 4
    "/api/unsubscribe/*" = 4

    # Next.js build output (JS/CSS chunks, the font): the same bytes for every
    # Guestroll install. /_next/image is not opened: no page uses next/image.
    "/_next/static/*" = 5

    # The tab and home-screen icons the pages link: static files of the build.
    "/favicon.ico"    = 6
    "/icon.svg"       = 6
    "/apple-icon.png" = 6
  }
}

# Any path holding a backslash is dropped before the ACCEPTs above: see
# pangolin_resource_rule.backslash_guard in rules.tf, which covers every
# resource with a path rule.

output "uptime_backup_guestroll_url" {
  description = "GUESTROLL - URL pour envoyer les heartbeats push"
  value       = local.backup_push_urls["guestroll"]
  sensitive   = true
}
