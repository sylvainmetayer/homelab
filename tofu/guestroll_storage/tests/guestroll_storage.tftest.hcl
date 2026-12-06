# Tests du module tofu/guestroll_storage : bucket privé versionné, cycle de
# vie, et un utilisateur S3 limité à ce bucket qui ne peut pas le reconfigurer.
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

run "bucket_is_versioned_encrypted_and_follows_the_role" {
  command = plan

  # Le rôle Ansible nomme le bucket et l'endpoint : les deux doivent se suivre.
  assert {
    condition = (
      strcontains(file("${path.module}/../../ansible/roles/guestroll/defaults/main.yml"), "\nguestroll_s3_bucket: ${ovh_cloud_project_storage.guestroll.name}\n") &&
      strcontains(file("${path.module}/../../ansible/roles/guestroll/defaults/main.yml"), "\nguestroll_s3_region: ${lower(ovh_cloud_project_storage.guestroll.region_name)}\n") &&
      strcontains(file("${path.module}/../../ansible/roles/guestroll/defaults/main.yml"), "\nguestroll_app_backup_s3_bucket: ${ovh_cloud_project_storage.backup.name}\n") &&
      strcontains(file("${path.module}/../../ansible/host_vars/demo-planning/variables.yaml"), "\ndemo_planning_s3_host: ${trimprefix(output.s3_endpoint, "https://")}\n")
    )
    error_message = "Bucket, région ou endpoint ne sont plus ceux du rôle guestroll (defaults/main.yml) ou du filtre de sortie (host_vars/demo-planning)."
  }

  assert {
    condition     = ovh_cloud_project_storage.guestroll.versioning.status == "enabled"
    error_message = "Le versioning doit rester activé : c'est la seule protection des fichiers, hors de Borg."
  }

  assert {
    condition     = ovh_cloud_project_storage.guestroll.encryption.sse_algorithm == "AES256"
    error_message = "Le chiffrement SSE-OMK doit rester activé."
  }

  assert {
    condition     = ovh_cloud_project_storage.backup.encryption.sse_algorithm == "AES256"
    error_message = "Le bucket des sauvegardes planifiées doit rester chiffré (SSE-OMK)."
  }

  assert {
    condition = alltrue([
      ovh_cloud_project_storage.guestroll.service_name == "fake-ovh-project-id",
      ovh_cloud_project_user.app.service_name == "fake-ovh-project-id",
      ovh_cloud_project_user.app.role_name == "objectstore_operator",
    ])
    error_message = "Toutes les ressources doivent viser le projet du secret SOPS, avec le rôle objectstore_operator."
  }
}

run "lifecycle_expires_old_versions" {
  command = plan

  assert {
    condition     = ovh_cloud_storage_object_bucket_lifecycle.guestroll.bucket_id == "EU-WEST-PAR_guestroll-sylvain"
    error_message = "Le cycle de vie doit viser le bucket par son identifiant <REGION>_<nom> (LIFECYCLE_BUCKETS de ovh_credentials.py)."
  }

  assert {
    condition = anytrue([
      for r in ovh_cloud_storage_object_bucket_lifecycle.guestroll.rules :
      r.filter == null && try(r.noncurrent_version_expiration.noncurrent_days, 0) >= 7 && r.status == "ENABLED"
    ])
    error_message = "Une règle globale doit garder les versions non courantes au moins une semaine, puis les faire expirer."
  }

  # OVH refuse expired_object_delete_marker dans une règle filtrée.
  assert {
    condition = anytrue([
      for r in ovh_cloud_storage_object_bucket_lifecycle.guestroll.rules :
      r.filter == null && try(r.expiration.expired_object_delete_marker, false) && r.status == "ENABLED"
    ])
    error_message = "Une règle sans filtre doit retirer les delete markers orphelins."
  }
}

run "app_user_is_limited_to_its_bucket" {
  command = plan

  assert {
    condition = alltrue([
      for st in jsondecode(ovh_cloud_project_user_s3_policy.app.policy).Statement :
      can(tolist(st.Action)) && alltrue([
        for r in st.Resource : contains([
          "arn:aws:s3:::guestroll-sylvain", "arn:aws:s3:::guestroll-sylvain/*",
          "arn:aws:s3:::guestroll-backup-sylvain", "arn:aws:s3:::guestroll-backup-sylvain/*",
        ], r)
      ])
    ])
    error_message = "La policy de l'appli ne doit nommer que ses deux buckets et leurs objets."
  }

  assert {
    condition = alltrue([
      for st in jsondecode(ovh_cloud_project_user_s3_policy.app.policy).Statement :
      st.Effect != "Allow" || alltrue([for a in st.Action : !strcontains(a, "*") && !startswith(a, "s3:PutBucket") && a != "s3:DeleteBucket" && a != "s3:PutLifecycleConfiguration" && a != "s3:ListBucketVersions"])
    ])
    error_message = "La policy de l'appli n'autorise ni joker ni reconfiguration du bucket."
  }

  # Le refus explicite tient même si l'utilisateur devenait propriétaire, sur
  # les deux buckets.
  assert {
    condition = anytrue([
      for st in jsondecode(ovh_cloud_project_user_s3_policy.app.policy).Statement :
      st.Effect == "Deny" && alltrue([for a in ["s3:DeleteBucket", "s3:PutBucketVersioning", "s3:PutLifecycleConfiguration", "s3:ListBucketVersions"] : contains(st.Action, a)]) &&
      contains(st.Resource, "arn:aws:s3:::guestroll-sylvain") && contains(st.Resource, "arn:aws:s3:::guestroll-backup-sylvain")
    ])
    error_message = "La policy de l'appli doit refuser la suppression du bucket, la reconfiguration du versioning et du cycle de vie, et la liste des versions (qui en donnerait les identifiants à supprimer)."
  }
}
