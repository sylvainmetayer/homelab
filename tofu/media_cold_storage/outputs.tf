output "bucket_name" {
  description = "Nom du bucket S3 OVH de la copie froide (media_cold_s3_bucket du rôle)"
  value       = ovh_cloud_project_storage.media_cold.name
}

output "s3_endpoint" {
  description = "Endpoint S3 du bucket (media_cold_s3_endpoint du rôle)"
  value       = "https://s3.${lower(var.region_name)}.io.cloud.ovh.net"
}

output "bucket_owner_id" {
  description = "Propriétaire du bucket : ne doit pas être l'utilisateur de rclone (check owner_is_not_the_rclone_user)"
  value       = ovh_cloud_project_storage.media_cold.owner_id
}

# À recopier dans secrets/ansible.sops.yaml : media_cold_bucket_access_key_id
# et media_cold_bucket_secret_access_key (README du module).
output "rclone_access_key" {
  description = "Access key S3 de rclone (clé SOPS media_cold_bucket_access_key_id)"
  value       = ovh_cloud_project_user_s3_credential.rclone.access_key_id
}

output "rclone_secret_key" {
  description = "Secret key S3 de rclone (clé SOPS media_cold_bucket_secret_access_key)"
  value       = ovh_cloud_project_user_s3_credential.rclone.secret_access_key
  sensitive   = true
}

# Le refus implicite OVH ne s'applique pas au propriétaire du bucket : si
# l'utilisateur de rclone l'était, seuls ses Deny explicites tiendraient.
check "owner_is_not_the_rclone_user" {
  assert {
    # owner_id est un nombre, l'id d'utilisateur une chaîne.
    condition     = tostring(ovh_cloud_project_storage.media_cold.owner_id) != ovh_cloud_project_user.rclone.id
    error_message = "Le propriétaire du bucket est l'utilisateur de rclone : le Deny explicite reste en place, mais vérifie la console OVH."
  }
}
