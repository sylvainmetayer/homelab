# Sauvegarde du miroir des dépôts GitHub (dépôt Borg git_mirror, rôle
# git_mirror, nas.yml). Moniteur à part, comme ceux de Jellyfin et des médias.
resource "uptimekuma_monitor_push" "backup_git_mirror" {
  name = "Backup Miroir GitHub"

  # Grouped under the Backup folder. See uptime_globals.tf.
  parent = uptimekuma_monitor_group.backups.id

  interval = local.backup_push_interval

  # A missed window or a pushed `down` pages at once. See uptime_globals.tf.
  max_retries    = local.push_down_max_retries
  retry_interval = 20
  active         = true
  tags           = [local.tofu_tag, { tag_id : uptimekuma_tag.backup.id }]

  notification_ids = local.alert_notification_ids
}

output "uptime_backup_git_mirror_url" {
  description = "MIROIR GITHUB (NAS) - URL pour envoyer les heartbeats push"
  value       = "${local.uptimekuma_endpoint}/api/push/${uptimekuma_monitor_push.backup_git_mirror.push_token}"
  sensitive   = true
}
