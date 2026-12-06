# Un seul utilisateur S3, celui de l'appli : il lit, écrit, liste et supprime
# dans ce bucket et nulle part ailleurs (Guestroll supprime une photo retirée
# par un invité ou un album entier). Il ne peut ni défaire le versioning ou le
# cycle de vie, ni supprimer le bucket, ni lister les versions. Chez OVH,
# s3:DeleteObject couvre aussi la suppression d'une version nommée (pas
# d'action s3:DeleteObjectVersion à refuser, tofu/keepass_backup). L'appli ne
# nomme jamais de version : ses suppressions posent un delete marker, et la
# version reste var.noncurrent_days jours. Une clé volée n'est pas couverte :
# un GET rend l'identifiant de la version courante (x-amz-version-id), qui
# suffit à la supprimer pour de bon. Le refus de lister les versions ne cache
# que les versions déjà supprimées.
#
# La même clé écrit les sauvegardes planifiées dans le second bucket
# (storage.tf), avec les mêmes droits : Guestroll y envoie un ZIP, liste, et
# supprime les plus anciens.
locals {
  bucket_arns  = [for b in [ovh_cloud_project_storage.guestroll, ovh_cloud_project_storage.backup] : "arn:aws:s3:::${b.name}"]
  objects_arns = [for arn in local.bucket_arns : "${arn}/*"]
}

resource "ovh_cloud_project_user" "app" {
  service_name = local.ovh_service_name
  description  = "guestroll_app"
  role_name    = "objectstore_operator"
}

resource "ovh_cloud_project_user_s3_credential" "app" {
  service_name = local.ovh_service_name
  user_id      = ovh_cloud_project_user.app.id
}

resource "ovh_cloud_project_user_s3_policy" "app" {
  service_name = local.ovh_service_name
  user_id      = ovh_cloud_project_user.app.id
  policy = jsonencode({
    "Statement" : [
      {
        # Ce que Guestroll 0.6.2 appelle (src/lib/storage/s3.ts) : GET, PUT,
        # DELETE, liste, et l'envoi en plusieurs morceaux des gros fichiers.
        "Sid" : "GuestrollReadWriteDelete",
        "Effect" : "Allow",
        "Action" : [
          "s3:GetObject",
          "s3:PutObject",
          "s3:DeleteObject",
          "s3:ListBucket",
          "s3:GetBucketLocation",
          "s3:ListMultipartUploadParts",
          "s3:ListBucketMultipartUploads",
          "s3:AbortMultipartUpload",
        ],
        "Resource" : concat(local.bucket_arns, local.objects_arns),
      },
      {
        # Refus explicite : chez OVH, le refus implicite ne s'applique pas au
        # propriétaire du bucket. Celui-ci prime même si l'appli l'était.
        "Sid" : "GuestrollNeverReconfigureBucket",
        "Effect" : "Deny",
        "Action" : [
          "s3:DeleteBucket",
          "s3:PutBucketVersioning",
          "s3:PutLifecycleConfiguration",
          "s3:ListBucketVersions",
        ],
        "Resource" : local.bucket_arns,
      },
    ]
  })
}
