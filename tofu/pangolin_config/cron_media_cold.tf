# Copie chiffrée des films et séries du NAS vers OVH Cold Archive
# (media-cold.timer, rôle media_cold, nas.yml), chaque nuit : le NAS pousse up
# quand l'envoi est fini, ou down avec le code de sortie de rclone et sa
# dernière erreur (dont « immutable file modified » : un fichier changé à la
# source n'est jamais écrasé chez OVH, voir ADR 0043). Pas une sauvegarde borg
# (aucun dépôt, rien dans .github/restore-test/apps.json) : rangé avec les
# healthchecks, comme « kDrive vers NAS ». Deux jours et une heure : une nuit
# manquée (NAS éteint) passe, pas deux.
resource "uptimekuma_monitor_push" "cron_media_cold" {
  name = "Films et séries vers OVH"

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

output "uptime_cron_media_cold_url" {
  description = "NAS - URL push de la copie froide des films et séries vers OVH (media_cold)"
  value       = "${local.uptimekuma_endpoint}/api/push/${uptimekuma_monitor_push.cron_media_cold.push_token}"
  sensitive   = true
}
