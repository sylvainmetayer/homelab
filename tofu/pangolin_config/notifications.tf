# ---------------------------------------------------------------------------
# Downtime alerting.
#
# Until this existed, Uptime Kuma watched every app but told nobody: gramps and
# scanopy served 503 for hours with no alert, and the outage was only found by
# reading the Pangolin API by hand. Monitoring without a notification channel
# is just a dashboard you have to remember to open.
#
# Uptime Kuma sends on both edges by default - once when a monitor goes DOWN,
# once when it comes back UP - so no extra configuration is needed for recovery
# alerts.
#
# Every monitor of this module alerts on ntfy (website_ntfy.tf). ntfy rides on
# Pangolin (ntfy.sylvain.cloud), Telegram does not, so what must reach the phone
# even then goes to both (alert_notification_ids): Pangolin, Pocket ID, ntfy,
# the backups and copies, the certificates of the private resources,
# the audit of the CI SSH key. The rest (app_notification_ids) is ntfy only since
# 2026-12-29: every outage rang twice. The SSH login monitors
# (ssh_login_monitors.tf) keep Telegram alone.
#
# No channel is the default any more: e-mail was (is_default = true), so a
# monitor made by hand in the UI (the professional ones) may list it, and
# loses its only alert when the apply deletes it. Before that apply, give each
# hand-made monitor Telegram or ntfy in the UI; one made afterwards gets no
# channel unless picked.
# ---------------------------------------------------------------------------
locals {
  # Sorted by id: Uptime Kuma returns notification_ids in ascending order,
  # and the provider compares the list as is, so [telegram, ntfy] (4, 3)
  # showed a change on every plan. sort() only takes strings, hence the
  # zero padding.
  alert_notification_ids = [
    for id in sort([
      for n in [uptimekuma_notification_telegram.supervision.id, uptimekuma_notification_ntfy.ntfy.id] :
      format("%012d", n)
    ]) : tonumber(id)
  ]
  app_notification_ids = [uptimekuma_notification_ntfy.ntfy.id]

  # What Telegram and ntfy say, in place of Uptime Kuma's « [name] [Down] msg »:
  # which service, since when, why, which page to open. The Liquid template is
  # rendered by Uptime Kuma at each alert (notification-provider.js). First
  # match on the monitor's name wins; no match links the alert table of
  # docs/supervision.md. The pages exist: .github/scripts/test_alert_runbooks.py.
  alert_docs_url = "https://docs.sylvain.cloud/"
  alert_runbooks = [
    ["Healthcheck Flip Planning", "flip-injoignable"],
    ["Healthcheck OpenPost", "flip-injoignable"],
    ["Healthcheck HealthLog", "healthlog"],
    ["Healthcheck", "appli-en-panne"],
    ["Backup", "sauvegarde-et-restauration"],
    ["Restore test", "sauvegarde-et-restauration"],
    ["vzdump", "test-restauration-vm"],
    ["S.M.A.R.T.", "sante-des-disques"],
    ["Mises à jour", "mises-a-jour-hotes"],
    ["Rotation des secrets", "rotation-des-secrets"],
    ["Clé de CI", "intrusion-premiere-heure"],
    ["kDrive vers NAS", "kdrive-nas"],
    ["Films et séries", "restaurer-films-froids"],
    ["DNS ", "dns-blocky"],
    ["Pocket ID", "pocket-id"],
    ["Passerelle IA", "passerelle-ia"],
    ["Dashboard Pangolin", "pangolin-injoignable"],
    ["API Pangolin", "pangolin-injoignable"],
  ]
  # Telegram parses HTML: a raw `<` or `&` in a message would get the whole
  # alert refused, hence the escape. ntfy shows plain text, and Uptime Kuma
  # already gives it the red and green circles as tags.
  alert_message = {
    for channel, esc in { telegram = " | escape", ntfy = "" } :
    channel => templatefile("${path.module}/uptime_alert.liquid.tftpl", {
      esc  = esc, rouge = channel == "telegram" ? "🔴 " : "", vert = channel == "telegram" ? "✅ " : ""
      docs = local.alert_docs_url, runbooks = local.alert_runbooks
    })
  }
}

# Telegram: the second alert of what matters most (alert_notification_ids
# above), and the only one of the SSH login monitors (ssh_login_monitors.tf),
# which must arrive at once.
#
# It replaces notification 1, "Supervision Telegram", made by hand, which
# cannot be imported: the UI stored its chat id as a JSON number and provider
# 0.4.0 fails to read it ("cannot unmarshal number into ...telegramChatID of
# type string"), on import as on every refresh. This one is created instead,
# same bot and chat (secrets/secrets.sops.yaml), and the hand-made one is deleted
# in the UI once the monitors point here - after checking that no hand-made
# monitor (the professional ones) still lists it, or that one loses its alert.
#
# Never edit this one in the UI: saving the form may store the chat id as a
# number again, and every refresh of this module would then fail as above.
resource "uptimekuma_notification_telegram" "supervision" {
  name = "Telegram"

  bot_token = local.telegram_bot_token
  chat_id   = local.telegram_chat_id

  # `is_default` and `apply_existing` are optional+computed.
  # Leaving them out means "whatever the API decides", which is exactly how
  # the health-check probes ended up silently unconfigured - so every one is
  # pinned here on purpose.
  is_default     = false # monitors are wired explicitly, none by default
  apply_existing = false

  server_url          = "https://api.telegram.org"
  send_silently       = false
  protect_content     = false
  use_template        = true
  template            = local.alert_message.telegram
  template_parse_mode = "HTML"
}
