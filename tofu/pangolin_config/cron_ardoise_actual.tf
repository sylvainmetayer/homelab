# Opérations d'Actual Budget marquées #ardoise, déposées à trier dans Ardoise
# (ardoise-actual.timer, rôle ardoise, docker.yml). Un passage par heure, up
# même sans opération ; un échec ne pousse rien.
#
# Six heures sans push : clé révoquée, version d'Actual trop récente pour
# l'image, ou timer arrêté. Une maintenance de PikaPods passe sans alerte.
resource "uptimekuma_monitor_push" "cron_ardoise_actual" {
  name        = "Ardoise : relevé d'Actual Budget"
  description = "Opérations marquées #ardoise dans Actual, déposées à trier dans Ardoise (ardoise-actual.timer, rôle ardoise). DOWN : aucun passage réussi depuis six heures."

  # Not a backup: grouped with the healthchecks. See uptime_globals.tf.
  parent = uptimekuma_monitor_group.self_hosted.id

  interval        = 60 * 60 * 6
  retry_interval  = 60 * 60
  max_retries     = 0
  resend_interval = 0
  upside_down     = false
  active          = true
  tags            = [local.tofu_tag, { tag_id : uptimekuma_tag.self_hosted.id }]

  notification_ids = local.alert_notification_ids
}

output "uptime_cron_ardoise_actual_url" {
  description = "VM docker - URL push du relevé d'Actual Budget (rôle ardoise, docker.yml)"
  value       = "${local.uptimekuma_endpoint}/api/push/${uptimekuma_monitor_push.cron_ardoise_actual.push_token}"
  sensitive   = true
}
