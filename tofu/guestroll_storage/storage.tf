# Bucket S3 OVH des fichiers de Guestroll (rôle Ansible guestroll, sur le VPS
# demo-planning, ADR 0039) : photos, vidéos, logos et messages vocaux des
# événements. Privé : Guestroll sert chaque fichier lui-même, après contrôle
# d'accès. La base SQLite n'y est pas (borgmatic).
#
# Versionné, sans Object Lock : c'est la seule protection des fichiers, qui ne
# passent pas par Borg. Une suppression par l'appli (un invité, un
# organisateur) ne pose qu'un delete marker, et la version reste
# var.noncurrent_days jours. Une clé de l'appli volée n'est pas couverte
# (user.tf). Pas de verrou : un album clos doit pouvoir être supprimé, et
# l'espace rendu.
resource "ovh_cloud_project_storage" "guestroll" {
  service_name = local.ovh_service_name
  region_name  = var.region_name
  name         = var.bucket_name

  versioning = {
    status = "enabled"
  }

  # SSE-OMK : chiffrement au repos côté OVH.
  encryption = {
    sse_algorithm = "AES256"
  }

  # Les photos des invités n'existent nulle part ailleurs tant que l'album
  # n'est pas exporté : un remplacement du bucket les emporterait.
  lifecycle {
    prevent_destroy = true
  }
}

# Sans cycle de vie, le versioning garderait pour toujours chaque fichier
# supprimé. Ressource de l'API v2, qui prend l'identifiant <REGION>_<nom> du
# bucket (comme tofu/keepass_backup, dont les limites d'OVH sont reprises :
# pas de préfixe vide, expired_object_delete_marker dans une règle sans filtre).
resource "ovh_cloud_storage_object_bucket_lifecycle" "guestroll" {
  service_name = local.ovh_service_name
  bucket_id    = "${var.region_name}_${ovh_cloud_project_storage.guestroll.name}"

  rules = [
    {
      id     = "noncurrent"
      status = "ENABLED"
      noncurrent_version_expiration = {
        noncurrent_days = var.noncurrent_days
      }
      # Une vidéo part en plusieurs morceaux : un envoi coupé en route en
      # laisserait, facturés sans jamais devenir un fichier.
      abort_incomplete_multipart_upload = {
        days_after_initiation = 2
      }
    },
    {
      id     = "delete-markers"
      status = "ENABLED"
      expiration = {
        expired_object_delete_marker = true
      }
    },
  ]
}
