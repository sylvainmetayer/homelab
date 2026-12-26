# Tests du module tofu/media_cold_storage : bucket privé versionné, sans cycle
# de vie, et un utilisateur S3 qui liste, écrit et lit sans jamais supprimer.
# Providers mockés, data source SOPS surchargée, variables de terraform.tfvars.

mock_provider "ovh" {}
mock_provider "sops" {}

override_data {
  target = data.sops_file.secrets
  values = {
    data = {
      OVH_CLOUD_PROJECT_ID = "fake-ovh-project-id"
    }
  }
}

variables {
  state_encryption_passphrase = "tofu-test-passphrase-not-a-secret"
}

run "bucket_is_versioned_and_follows_the_role" {
  command = plan

  # Le rôle Ansible nomme le bucket et l'endpoint : les deux doivent se suivre.
  assert {
    condition = (
      strcontains(file("${path.module}/../../ansible/roles/media_cold/defaults/main.yml"), "\nmedia_cold_s3_bucket: ${ovh_cloud_project_storage.media_cold.name}\n") &&
      strcontains(file("${path.module}/../../ansible/roles/media_cold/defaults/main.yml"), "\nmedia_cold_s3_endpoint: ${output.s3_endpoint}\n")
    )
    error_message = "Bucket ou endpoint ne sont plus ceux du rôle media_cold (defaults/main.yml)."
  }

  assert {
    condition     = ovh_cloud_project_storage.media_cold.versioning.status == "enabled"
    error_message = "Le versioning doit rester activé : il garde l'original si une clé volée en écrase un."
  }

  assert {
    condition = alltrue([
      ovh_cloud_project_storage.media_cold.service_name == "fake-ovh-project-id",
      ovh_cloud_project_user.rclone.service_name == "fake-ovh-project-id",
      ovh_cloud_project_user.rclone.role_name == "objectstore_operator",
    ])
    error_message = "Toutes les ressources doivent viser le projet du secret SOPS, avec le rôle objectstore_operator."
  }
}

run "rclone_user_never_deletes" {
  command = plan

  assert {
    condition = alltrue([
      for st in jsondecode(ovh_cloud_project_user_s3_policy.rclone.policy).Statement :
      alltrue([
        for r in st.Resource : contains(["arn:aws:s3:::media-froid-sylvain", "arn:aws:s3:::media-froid-sylvain/*"], r)
      ])
    ])
    error_message = "La policy de rclone ne doit nommer que son bucket et ses objets."
  }

  # Une suppression avant 180 jours est facturée en entier, et la copie est la
  # seule hors de la maison.
  assert {
    condition = alltrue([
      for st in jsondecode(ovh_cloud_project_user_s3_policy.rclone.policy).Statement :
      st.Effect != "Allow" || alltrue([for a in st.Action : !strcontains(a, "*") && !startswith(a, "s3:Delete") && !startswith(a, "s3:PutBucket") && a != "s3:PutLifecycleConfiguration"])
    ])
    error_message = "La policy de rclone n'autorise ni joker, ni suppression, ni reconfiguration du bucket."
  }

  # Le refus explicite tient même si l'utilisateur devenait propriétaire.
  assert {
    condition = anytrue([
      for st in jsondecode(ovh_cloud_project_user_s3_policy.rclone.policy).Statement :
      st.Effect == "Deny" && alltrue([for a in ["s3:DeleteObject", "s3:DeleteBucket", "s3:PutBucketVersioning", "s3:PutLifecycleConfiguration"] : contains(st.Action, a)])
    ])
    error_message = "La policy de rclone doit refuser la suppression d'objet et de bucket, et la reconfiguration du versioning et du cycle de vie."
  }

  # L'API OVH refuse toute la policy si une action lui est inconnue : ces
  # trois-là et RestoreObject (absent de sa liste) en sont.
  assert {
    condition = alltrue([
      for st in jsondecode(ovh_cloud_project_user_s3_policy.rclone.policy).Statement : alltrue([
        for a in st.Action : !contains(["s3:DeleteObjectVersion", "s3:GetObjectVersion", "s3:RestoreObject"], a)
      ])
    ])
    error_message = "OVH ne connaît pas cette action : l'apply de la policy échouerait."
  }

  # Pas de cycle de vie dans ce module : il demanderait un jeton renouvelé.
  assert {
    condition     = !strcontains(join("", [for f in fileset(path.module, "*.tf") : file("${path.module}/${f}")]), "ovh_cloud_storage_object_bucket_lifecycle\" ")
    error_message = "Pas de ressource de cycle de vie ici (jeton OVH à renouveler, LIFECYCLE_BUCKETS)."
  }
}
