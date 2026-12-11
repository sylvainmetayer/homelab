# Miroir des dépôts GitHub sur le NAS (git-mirror.timer, rôle git_mirror,
# nas.yml), chaque nuit : le NAS pousse up avec le nombre de dépôts à jour, ou
# down avec ceux en échec. Sa sauvegarde borg a son moniteur à part
# (backup_git_mirror.tf). Deux jours et une heure : une nuit manquée (NAS
# éteint) passe, pas deux.
resource "uptimekuma_monitor_push" "cron_git_mirror" {
  name = "Miroir GitHub"

  # Not a backup: grouped with the healthchecks. See uptime_globals.tf.
  parent = uptimekuma_monitor_group.self_hosted.id

  interval = 60 * 60 * 49

  # The job pushes `down` with its reason: page at once. See uptime_globals.tf.
  max_retries    = local.push_down_max_retries
  retry_interval = 20
  active         = true
  tags           = [local.tofu_tag, { tag_id : uptimekuma_tag.self_hosted.id }]

  notification_ids = local.alert_notification_ids
}

output "uptime_cron_git_mirror_url" {
  description = "NAS - URL push du miroir nocturne des dépôts GitHub (git_mirror)"
  value       = "${local.uptimekuma_endpoint}/api/push/${uptimekuma_monitor_push.cron_git_mirror.push_token}"
  sensitive   = true
}
