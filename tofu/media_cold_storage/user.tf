# Un seul utilisateur S3, celui de rclone sur le NAS : il liste, écrit et lit,
# jamais ne supprime (rclone copy n'en a pas besoin ; une suppression avant
# 180 jours est de toute façon facturée en entier). Il ne peut ni défaire le
# versioning, ni supprimer le bucket. Chez OVH, s3:DeleteObject couvre aussi la
# suppression d'une version nommée (tofu/keepass_backup).
#
# Pas de s3:RestoreObject : absent de la liste des actions que la policy OVH
# accepte (elle refuse toute la policy sur une action inconnue). Une
# restauration se demande avec la clé d'administration du projet
# (docs/runbooks/restaurer-films-froids.md).
resource "ovh_cloud_project_user" "rclone" {
  service_name = local.ovh_service_name
  description  = "media_cold_rclone"
  role_name    = "objectstore_operator"
}

resource "ovh_cloud_project_user_s3_credential" "rclone" {
  service_name = local.ovh_service_name
  user_id      = ovh_cloud_project_user.rclone.id
}

resource "ovh_cloud_project_user_s3_policy" "rclone" {
  service_name = local.ovh_service_name
  user_id      = ovh_cloud_project_user.rclone.id
  policy = jsonencode({
    "Statement" : [
      {
        # Ce que rclone copy appelle : liste, envoi (en morceaux pour les gros
        # fichiers), lecture pour comparer et pour la restauration. Pas de
        # CreateBucket : le remote porte no_check_bucket.
        "Sid" : "MediaColdListWriteRead",
        "Effect" : "Allow",
        "Action" : [
          "s3:GetObject",
          "s3:PutObject",
          "s3:ListBucket",
          "s3:GetBucketLocation",
          "s3:ListMultipartUploadParts",
          "s3:ListBucketMultipartUploads",
          "s3:AbortMultipartUpload",
        ],
        "Resource" : [
          "arn:aws:s3:::${ovh_cloud_project_storage.media_cold.name}",
          "arn:aws:s3:::${ovh_cloud_project_storage.media_cold.name}/*",
        ],
      },
      {
        # Refus explicite : chez OVH, le refus implicite ne s'applique pas au
        # propriétaire du bucket (check owner_is_not_the_rclone_user).
        "Sid" : "MediaColdNeverDeleteOrReconfigure",
        "Effect" : "Deny",
        "Action" : [
          "s3:DeleteObject",
          "s3:DeleteBucket",
          "s3:PutBucketVersioning",
          "s3:PutLifecycleConfiguration",
        ],
        "Resource" : [
          "arn:aws:s3:::${ovh_cloud_project_storage.media_cold.name}",
          "arn:aws:s3:::${ovh_cloud_project_storage.media_cold.name}/*",
        ],
      },
    ]
  })
}
