# Bucket S3 OVH dédié au dépôt restic des bases KeePass (rôle dotfiles
# keepass_backup).
#
# Object Lock en mode GOVERNANCE avec une rétention par défaut : aucune version
# d'objet ne peut être détruite avant l'échéance, même avec une clé compromise.
# Les suppressions de restic (verrous, prune annuel) restent possibles : sans
# versionId, elles ne posent qu'un delete marker. Object Lock ne s'active qu'à
# la création du bucket et active de lui-même le versioning.
resource "ovh_cloud_project_storage" "keepass_backup" {
  service_name = local.ovh_service_name
  region_name  = var.region_name
  name         = var.bucket_name

  versioning = {
    status = "enabled"
  }

  object_lock = {
    status = "enabled"
    rule = {
      mode   = "governance"
      period = var.object_lock_period
    }
  }

  # SSE-OMK : chiffrement au repos côté OVH, en plus du chiffrement restic.
  encryption = {
    sse_algorithm = "AES256"
  }

  # Les sauvegardes des KeePass : un remplacement du bucket les emporterait.
  lifecycle {
    prevent_destroy = true
  }
}

# Garde-fou de la migration : l'ancienne ressource (API v1) sort du state sans
# être détruite, sa destruction supprimerait les règles du bucket. À retirer
# une fois la migration appliquée (README du module).
removed {
  from = ovh_cloud_project_storage_object_bucket_lifecycle_configuration.keepass_backup

  lifecycle {
    destroy = false
  }
}

# Sans cycle de vie, le versioning garderait tout pour toujours : chaque verrou
# restic laisse une version, et le prune annuel ne libérerait aucun espace.
# Les versions verrouillées ne peuvent pas expirer avant la fin de la rétention
# Object Lock : les durées ci-dessous s'appliquent au-delà.
#
# Ressource de l'API Public Cloud v2 (l'ancienne, ovh_cloud_project_storage_object_bucket_lifecycle_configuration,
# est dépréciée depuis ovh 2.26.0) : elle prend l'identifiant du bucket, pas
# région et nom. Le bucket reste géré par ovh_cloud_project_storage (API v1),
# d'où l'identifiant bâti à la main au format <REGION>_<nom> (README du module).
resource "ovh_cloud_storage_object_bucket_lifecycle" "keepass_backup" {
  service_name = local.ovh_service_name
  bucket_id    = "${var.region_name}_${ovh_cloud_project_storage.keepass_backup.name}"

  rules = [
    {
      id     = "locks"
      status = "ENABLED"
      filter = {
        prefix = "locks/"
      }
      noncurrent_version_expiration = {
        noncurrent_days = 1
      }
    },
    {
      # Bien plus long que le test de restauration mensuel : un écrasement
      # malveillant est vu avant que la bonne version expire.
      id     = "noncurrent"
      status = "ENABLED"
      filter = {
        prefix = ""
      }
      noncurrent_version_expiration = {
        noncurrent_days = var.noncurrent_days
      }
      abort_incomplete_multipart_upload = {
        days_after_initiation = 7
      }
    },
    {
      # Retire les delete markers restés seuls une fois leurs versions
      # expirées (verrous restic, objets du prune). OVH refuse cette action
      # dans une règle qui a un filtre : règle à part, sur tout le bucket.
      id     = "delete-markers"
      status = "ENABLED"
      expiration = {
        expired_object_delete_marker = true
      }
    },
  ]
}
