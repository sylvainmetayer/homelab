# Factures OVH vers Papra (papra-ovh.timer, rôle papra, docker.yml). Une fois
# par jour, la VM docker pousse up, même sans facture nouvelle ; un échec
# (clé OVH périmée, API en panne, PDF refusé) pousse down tout de suite.
#
# Un jour et demi sans push : le timer ne tourne plus, ou le script est mort
# avant de pousser : DOWN. Sans max_retries : un down poussé notifie tout de
# suite, Telegram compris ; le passage suivant repousse up.
resource "uptimekuma_monitor_push" "cron_papra_ovh" {
  name        = "Papra : factures OVH"
  description = "Factures OVH déposées dans Papra (papra-ovh.timer, rôle papra). DOWN : échec d'un passage (clé OVH, API, PDF refusé), ou plus de passage depuis un jour et demi."

  # Not a backup: grouped with the healthchecks. See uptime_globals.tf.
  parent = uptimekuma_monitor_group.self_hosted.id

  interval        = 60 * 60 * 36
  retry_interval  = 60 * 60 * 6
  max_retries     = 0
  resend_interval = 0
  upside_down     = false
  active          = true
  tags            = [local.tofu_tag, { tag_id : uptimekuma_tag.self_hosted.id }]

  notification_ids = local.alert_notification_ids
}

output "uptime_cron_papra_ovh_url" {
  description = "VM docker - URL push des factures OVH vers Papra (rôle papra, docker.yml)"
  value       = "${local.uptimekuma_endpoint}/api/push/${uptimekuma_monitor_push.cron_papra_ovh.push_token}"
  sensitive   = true
}
