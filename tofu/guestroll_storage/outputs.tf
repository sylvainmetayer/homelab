output "bucket_name" {
  description = "Nom du bucket S3 OVH de Guestroll (guestroll_s3_bucket du rôle)"
  value       = ovh_cloud_project_storage.guestroll.name
}

output "s3_endpoint" {
  description = "Endpoint S3 du bucket (guestroll_s3_endpoint du rôle, et le nom ouvert dans le filtre de sortie de demo-planning)"
  value       = "https://s3.${lower(var.region_name)}.io.cloud.ovh.net"
}

output "bucket_owner_id" {
  description = "Propriétaire du bucket : ne doit pas être l'utilisateur de l'appli (check owner_is_not_the_app_user)"
  value       = ovh_cloud_project_storage.guestroll.owner_id
}

# À recopier dans secrets/ansible.sops.yaml : guestroll_bucket_access_key_id
# et guestroll_bucket_secret_access_key (README du module).
output "app_access_key" {
  description = "Access key S3 de l'utilisateur de l'appli (clé SOPS guestroll_bucket_access_key_id)"
  value       = ovh_cloud_project_user_s3_credential.app.access_key_id
}

output "app_secret_key" {
  description = "Secret key S3 de l'utilisateur de l'appli (clé SOPS guestroll_bucket_secret_access_key)"
  value       = ovh_cloud_project_user_s3_credential.app.secret_access_key
  sensitive   = true
}

# Le refus implicite OVH ne s'applique pas au propriétaire du bucket : si
# l'utilisateur de l'appli l'était, seuls ses Deny explicites tiendraient.
check "owner_is_not_the_app_user" {
  assert {
    # owner_id est un nombre, l'id d'utilisateur une chaîne.
    condition     = tostring(ovh_cloud_project_storage.guestroll.owner_id) != ovh_cloud_project_user.app.id
    error_message = "Le propriétaire du bucket est l'utilisateur de l'appli : le Deny explicite reste en place, mais vérifie la console OVH."
  }

  assert {
    condition     = tostring(ovh_cloud_project_storage.backup.owner_id) != ovh_cloud_project_user.app.id
    error_message = "Le propriétaire du bucket des sauvegardes est l'utilisateur de l'appli : le Deny explicite reste en place, mais vérifie la console OVH."
  }
}

output "backup_bucket_name" {
  description = "Nom du bucket des sauvegardes planifiées de Guestroll (guestroll_app_backup_s3_bucket du rôle)"
  value       = ovh_cloud_project_storage.backup.name
}
