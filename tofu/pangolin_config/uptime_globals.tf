resource "uptimekuma_tag" "backup" {
  name  = "backup"
  color = "#0066cc"
}

resource "uptimekuma_tag" "self_hosted" {
  name  = "self_hosted"
  color = "#00ffe1"
}

# Ownership marker. Every monitor and folder this configuration creates carries
# it, so "what is in the code" is answerable from the Uptime Kuma UI alone -
# which is what the 45 undeclared monitors found in the August 2026 audit cost a
# socket.io dump to establish.
resource "uptimekuma_tag" "managed_by" {
  name  = "managed-by"
  color = "#7b42bc"
}

# No local of pins for the monitors, unlike local.resource_pins
# (resource_defaults.tf): in breml/uptimekuma 0.8.1, as in every version since
# 0.4.0 (re-checked on the upgrade to 0.8.1, 2026-12-21: notification_ids
# became a set, no default moved; the status page now reads its show_* flags
# back), every optional+computed attribute of uptimekuma_monitor_push, _group,
# _http and _http_keyword (upside_down, active, max_retries,
# accepted_status_codes, ignore_tls...) carries a static provider default
# (resource_monitor_base.go,
# resource_monitor_http_base.go) and is read back from the server on refresh.
# Left out, it is pinned to that default: a box ticked in the UI (upside_down
# on a push monitor, green with no push) shows in the next plan as an update
# back. Re-check on a provider upgrade: an attribute that loses its default
# becomes "(known after apply)", the silent shape pangolin_resource had.
locals {
  # Spelled out once: a tag with a value is a per-monitor association, not a
  # property of the tag itself, so it has to be repeated on every resource.
  tofu_tag = { tag_id : uptimekuma_tag.managed_by.id, value : "tofu" }

  # Cadence of every HTTP monitor (app healthchecks, the Pangolin dashboard,
  # the external sites); push monitors keep their own. Every five minutes
  # since 2026-10-29: at one probe a minute, the healthchecks were 990k of
  # the 1.52M lines of Pangolin's request log (each goes through an access
  # token) and weighed on its SQLite, where "database is locked" was seen.
  #
  # A failed probe turns the monitor PENDING and retries once a minute later;
  # only the second failure in a row is a DOWN and pages (notifications.tf). So
  # a blip shorter than a minute never pages, and a real outage pages within
  # interval + retry_interval, six minutes at worst (plus each attempt's
  # timeout when the app hangs rather than refuses). resend_interval 0: one
  # alert per outage, no reminder.
  http_probe = {
    interval        = 60 * 5
    max_retries     = 1
    retry_interval  = 60
    resend_interval = 0
  }

  # Window of every backup push monitor (uptimekuma_monitor_push.backup,
  # backup_pangolin, backup_jellyfin). The borgmatic timers fire at a fixed
  # local time (01:00, 02:30 on the NAS, Europe/Paris) and each configuration
  # pushes only when it ends, finish or fail (no push at the start since
  # 2026-11-11, #1373: a killed borgmatic must not leave the monitor green), so
  # the window runs from one night's end to the next: the night the clocks go
  # back, two runs are 25 h apart, and a configuration that waits behind slower
  # ones, or runs longer (a check night), than the night before pushes later
  # still (runs measured 2026-11-02: 1 to 6 min, 20 min on the Pi). At exactly 24 h, both paged a backup that did
  # run. 26 h leaves an hour over the clock change, and a missed night pages
  # about two hours after the usual end of the run, with no retry on top
  # (max_retries = local.push_down_max_retries, below): until 2026-11-02 the
  # provider default of 3 retries also turned a pushed `down` (borgmatic's
  # `fail` hook) into a PENDING that paged only when the window ran out, a
  # day after the failure. Uptime Kuma caps a push monitor at 24 days, far
  # above.
  backup_push_interval = 60 * 60 * 26

  # Retries of the push monitors whose job pushes `status=down` with its
  # reason (update_notify, vzdump and borg restore tests, secrets rotation,
  # Storage Box quota, every backup): none, so that push pages at once. Left
  # to the provider default (3), a pushed down only turned the monitor
  # PENDING (Uptime Kuma 2.5.9, determineStatus in api-router.js), and
  # nothing re-checks a push monitor before its window ends (monitor.js): the
  # down paged one window after the last success, a failed restore test 20
  # days later, a failed update check up to 15. A missing push still pages
  # at the end of the window, as before.
  push_down_max_retries = 0
}

resource "uptimekuma_monitor_group" "backups" {
  name   = "Backup"
  active = true
  tags   = [local.tofu_tag]
}

resource "uptimekuma_monitor_group" "self_hosted" {
  name   = "Self-hosted"
  active = true
  tags   = [local.tofu_tag]
}
