# ---------------------------------------------------------------------------
# Public apps: Pangolin resources, their targets and their monitoring.
#
# What every public app needs is written once here, for_each over
# local.websites: the resource with its pins and its maintenance page, the SSO
# role binding, the target and its probe, the healthcheck access token, the
# inverted-keyword monitor and the backup push monitor. Each website_<app>.tf
# keeps only what is its own:
#
#   - `local.<app>_website`, its entry in local.websites (fields below);
#   - its path rules (`local.<app>_*_paths`, turned into rules by
#     local.path_bypasses in rules.tf), its other rules and extra tokens;
#   - its outputs: `uptime_backup_<app>_url`, read by Ansible. An output
#     cannot be generated, hence one block each, reading local.backup_push_urls
#     below. No `<app>_access_token` output (a key past the SSO within
#     `tofu output`, for no reader), except flip_planning's and
#     demo_planning's, which a test reads; when debugging, `tofu console`
#     then `local.healthcheck_access_tokens["<app>"]`.
#
# The key is the former resource name (e.g. `demo_planning`). Renaming
# one without a moved block recreates its access token, which breaks the
# monitor headers and the `*_access_token` outputs, and its push monitor,
# whose push URL every backup job reads from this state.
#
# Entry fields - only name, subdomain, domain_id and homepage are required:
#
#   sso          default true. false only for Betisier, Promptoramix, Demo Planning and Demo Ardoise, pinned by the
#                `every_public_resource_applies_its_rules` test. Overridden to
#                true by local.php_lockdown_sso (php_lockdown.tf).
#   enabled      default local.resource_pins.enabled. false pauses the app
#                (docs/runbooks/app-en-pause.md): it also pauses the
#                healthcheck and backup monitors, since the role then stops
#                the app and removes its borgmatic configuration, and turns
#                off its targets' Pangolin probes (hc_enabled). Nothing is
#                destroyed: tokens, push URL and monitor history stay.
#   role         slug of pangolin_role.apps (roles.tf) bound to the resource.
#                Absent: no binding (Betisier, Promptoramix, Demo Planning and Demo Ardoise have no SSO).
#   healthcheck  default true: an access token and an inverted-keyword monitor.
#                false (homepage): neither; the
#                target probe (hc_*) and check.target_health still show a failure.
#   monitor_path default "": path the inverted-keyword monitor appends to the
#                resource URL. For an app whose root answers no 2xx GET
#                (Promptoramix only takes POSTs there, and a 405 is DOWN for
#                Uptime Kuma; VictoriaLogs' vmauth answers 401 without its
#                account): its own health endpoint instead. Or whose root
#                redirects (BookStack, FreshRSS, Nextcloud): the page it lands
#                on, one request per probe instead of two.
#   backup       default false: a push monitor "Backup <name>".
#   target       the probed target: site_id, ip, port; optionally path and
#                priority (path routing, see website_flip_planning.tf), hc_path
#                (default "/") and hc_port (default port). On the `local` site
#                (pangolin_site.pangolin: a container of the Pangolin server,
#                ntfy) it is not probed, see hc_enabled below.
#   sub_targets  more targets on the same resource, keyed by a suffix: the
#                address is pangolin_target.website["<app>_<suffix>"].
#   homepage     required: the app's link on Homepage (group, description,
#                optional icon and title, see website_homepage.tf), or null
#                for no link.
# ---------------------------------------------------------------------------

locals {
  websites = {
    ardoise                 = local.ardoise_website
    bentopdf                = local.bentopdf_website
    beszel                  = local.beszel_website
    betisier                = local.betisier_website
    dawarich                = local.dawarich_website
    demo_ardoise            = local.demo_ardoise_website
    demo_planning           = local.demo_planning_website
    enclosed                = local.enclosed_website
    flip_planning           = local.flip_planning_website
    grocy                   = local.grocy_website
    guestroll               = local.guestroll_website
    healthlog               = local.healthlog_website
    homebox                 = local.homebox_website
    homepage                = local.homepage_website
    immich                  = local.immich_website
    immich_power_tools      = local.immich_power_tools_website
    immich_selfie_timelapse = local.immich_selfie_timelapse_website
    jellystat               = local.jellystat_website
    karakeep                = local.karakeep_website
    monica                  = local.monica_website
    monica_crm              = local.monica_crm_website
    neonova                 = local.neonova_website
    neonova_apercu          = local.neonova_apercu_website
    neonova_outils          = local.neonova_outils_website
    nextcloud               = local.nextcloud_website
    ntfy                    = local.ntfy_website
    openwebui               = local.openwebui_website
    pairdrop                = local.pairdrop_website
    papra                   = local.papra_website
    openpost                = local.openpost_website
    promptoramix            = local.promptoramix_website
    rss                     = local.rss_website
    vitrine_asso            = local.vitrine_asso_website
    speedtest_tracker       = local.speedtest_tracker_website
    trek                    = local.trek_website
    victoria_logs           = local.victoria_logs_website
    wiki                    = local.wiki_website
    wishlist                = local.wishlist_website
    yamtrack                = local.yamtrack_website
  }

  # `target` under the app's own key, each sub_target under "<app>_<suffix>":
  # the names the standalone pangolin_target resources had.
  website_targets = merge([
    for key, website in local.websites : merge(
      lookup(website, "target", null) == null ? {} : { (key) = merge(website.target, { website = key }) },
      { for suffix, target in lookup(website, "sub_targets", {}) : "${key}_${suffix}" => merge(target, { website = key }) },
    )
  ]...)

  # Entries that get an access token and an inverted-keyword monitor.
  healthchecked_websites = {
    for key, website in local.websites : key => website if lookup(website, "healthcheck", true)
  }

  # What the outputs of each website_<app>.tf read, in the format they always
  # had.
  healthcheck_access_tokens = {
    for key, token in pangolin_resource_access_token.healthcheck :
    key => jsonencode({ id = token.id, token = token.token })
  }

  backup_push_urls = {
    for key, monitor in uptimekuma_monitor_push.backup :
    key => "${local.uptimekuma_endpoint}/api/push/${monitor.push_token}"
  }
}

resource "pangolin_resource" "website" {
  for_each = local.websites

  name        = each.value.name
  subdomain   = each.value.subdomain
  domain_id   = each.value.domain_id
  sso         = contains(local.php_lockdown_sso, each.key) || lookup(each.value, "sso", true)
  apply_rules = true

  # Optional+computed: pinned so a plan can disagree with the API. See
  # resource_defaults.tf. `enabled` is the only one an entry may override.
  mode                    = local.resource_pins.mode
  ssl                     = local.resource_pins.ssl
  enabled                 = lookup(each.value, "enabled", local.resource_pins.enabled)
  block_access            = local.resource_pins.block_access
  email_whitelist_enabled = local.resource_pins.email_whitelist_enabled
  sticky_session          = local.resource_pins.sticky_session
  resource_policy_id      = local.resource_pins.resource_policy_id

  # Behind the SSO, the login page jumps straight to Pocket ID (Pangolin's
  # AutoLoginHandler): one click less for the household. Break glass: the
  # dashboard's own login page keeps the local form (internal owner account),
  # and its session also opens the resources. Public resources (sso = false)
  # have no login page: null, left computed (it cannot be pinned to null).
  skip_to_idp_id = (contains(local.php_lockdown_sso, each.key) || lookup(each.value, "sso", true)) ? pangolin_idp.pocket_id.id : null

  # Maintenance screen served automatically while no target is healthy.
  # See maintenance.tf.
  maintenance_mode_enabled = local.maintenance.enabled
  maintenance_mode_type    = local.maintenance.type
  maintenance_title        = local.maintenance.title
  maintenance_message      = local.maintenance.message

  # `headers` reste absent et `response_headers` vaut null sauf entrée qui le
  # déclare : ils ne sont pas computed, le fork les relit et l'absence vaut
  # « aucun ». Un en-tête ajouté dans l'UI se voit au plan et le prochain apply
  # le retire. Traefik pose les en-têtes de sécurité pour tout le monde
  # (security-headers@file).
  response_headers = lookup(each.value, "response_headers", null)
}

resource "pangolin_resource_role" "website" {
  for_each = { for key, website in local.websites : key => website if lookup(website, "role", null) != null }

  resource_id = pangolin_resource.website[each.key].id
  role_id     = pangolin_role.apps[each.value.role].id
}

# Health checks: `hc_scheme` / `hc_mode` / `hc_port` are optional+computed, and
# Pangolin stores them as NULL when Tofu does not send them - it does not fill
# in a default. A probe with no scheme never succeeds: gramps and scanopy, then
# the three Flip Planning targets sat at hcHealth="unhealthy" and Traefik
# dropped them from the load balancer ("no available server"). Declared
# explicitly so the probes can actually run. `hc_hostname` is not inferred from
# `ip` either: it is set to it, so the probe sends the right Host to the right
# container.
#
# Path routing: `path` set means a prefix match, and the catch-all "/" must
# carry the LOWEST priority number of its resource or it swallows the other
# prefixes (pinned by the `catch_all_target_has_lowest_priority` test).
resource "pangolin_target" "website" {
  for_each = local.website_targets

  resource_id     = pangolin_resource.website[each.value.website].id
  site_id         = each.value.site_id
  ip              = each.value.ip
  port            = each.value.port
  method          = "http"
  path            = lookup(each.value, "path", null)
  path_match_type = lookup(each.value, "path", null) == null ? null : "prefix"
  priority        = lookup(each.value, "priority", null)

  # Off on a paused app's targets (entry `enabled = false`): Newt would probe
  # a stopped container every hc_unhealthy_interval for months, thousands of
  # failures for nothing, and a disabled resource has no route anyway. The
  # other fields stay pinned, ready for the day the app comes back.
  #
  # Off too on a target of the instance's own `local` site (ntfy, on the
  # Pangolin server): probes are run by a Newt, and a local site has none.
  # Pangolin stores hcHealth = "unhealthy" when a target is created with its
  # probe on (createTarget.ts), nothing ever reports it healthy, and Traefik
  # drops an unhealthy target: enabled there, the probe would keep the
  # resource on 503 for good. The inverted-keyword monitor still pages: with
  # no target answering, Traefik's 502 is DOWN for Uptime Kuma.
  hc_enabled  = pangolin_resource.website[each.value.website].enabled && each.value.site_id != pangolin_site.pangolin.id
  hc_scheme   = "http"
  hc_mode     = "http"
  hc_port     = lookup(each.value, "hc_port", each.value.port)
  hc_hostname = each.value.ip
  hc_path     = lookup(each.value, "hc_path", "/")
  hc_method   = "GET"
  hc_status   = 200
  # What the probe is for: the automatic maintenance page (served once every
  # target of a resource is unhealthy, maintenance.tf) and the target_health
  # check (rules.tf). No resource load-balances two targets on one path, so
  # there is no failover to speed up. A minute between healthy probes (was 30
  # s) halves the probe lines in every app's access log, now shipped to
  # VictoriaLogs; a dead app gets the maintenance page within
  # hc_unhealthy_threshold minutes (Traefik answers 502 until then, which
  # Uptime Kuma reads as DOWN all the same), and the 10 s unhealthy interval
  # keeps recovery fast.
  hc_interval            = 60
  hc_unhealthy_interval  = 10
  hc_timeout             = 5
  hc_healthy_threshold   = 2
  hc_unhealthy_threshold = 3
}

# The healthcheck's way past the SSO wall, sent by the monitor below as
# headers. Same blind spot on every SSO app: a revoked token shows Pangolin's
# login page, which holds no maintenance title either.
resource "pangolin_resource_access_token" "healthcheck" {
  for_each = local.healthchecked_websites

  resource_id = pangolin_resource.website[each.key].id
  title       = "Healthcheck ${pangolin_resource.website[each.key].name}"
}

resource "uptimekuma_monitor_http_keyword" "healthcheck" {
  for_each = local.healthchecked_websites

  name = "Healthcheck ${pangolin_resource.website[each.key].name}"

  # Grouped under the Self-hosted folder. See uptime_globals.tf.
  parent          = uptimekuma_monitor_group.self_hosted.id
  url             = "https://${pangolin_resource.website[each.key].full_domain}${lookup(each.value, "monitor_path", "")}"
  interval        = local.http_probe.interval
  timeout         = 30
  max_retries     = local.http_probe.max_retries
  retry_interval  = local.http_probe.retry_interval
  resend_interval = local.http_probe.resend_interval
  active          = pangolin_resource.website[each.key].enabled
  method          = "GET"

  # Inverted keyword on the maintenance title. See maintenance.tf.
  keyword        = local.maintenance.title
  invert_keyword = true
  headers = jsonencode({
    "P-Access-Token-Id" = tostring(pangolin_resource_access_token.healthcheck[each.key].id),
    "P-Access-Token"    = pangolin_resource_access_token.healthcheck[each.key].token
  })
  expiry_notification = true
  tags                = [local.tofu_tag, { tag_id : uptimekuma_tag.self_hosted.id }]

  notification_ids = local.alert_notification_ids
}

# Every backup job pushes here (the URL is the `uptime_backup_<app>_url` output
# of the app's file, read by its playbook) after a successful run.
resource "uptimekuma_monitor_push" "backup" {
  for_each = { for key, website in local.websites : key => website if lookup(website, "backup", false) }

  name = "Backup ${pangolin_resource.website[each.key].name}"

  # Grouped under the Backup folder. See uptime_globals.tf.
  parent = uptimekuma_monitor_group.backups.id

  interval = local.backup_push_interval

  # A missed window or a pushed `down` pages at once. See uptime_globals.tf.
  max_retries    = local.push_down_max_retries
  retry_interval = 20
  # A paused app (enabled = false) runs no backup: nothing to wait for.
  active = pangolin_resource.website[each.key].enabled
  tags   = [local.tofu_tag, { tag_id : uptimekuma_tag.backup.id }]

  notification_ids = local.alert_notification_ids
}
