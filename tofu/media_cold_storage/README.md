# tofu/media_cold_storage

Bucket S3 OVH `media-froid-sylvain` (EU-WEST-PAR) de la copie froide chiffrée des médias du NAS (rôle `media_cold`, [ADR 0043](../../docs/adr/0043-copie-froide-des-films.md)). Objets envoyés en classe `DEEP_ARCHIVE` par rclone : bucket ordinaire, versionné, `prevent_destroy`, **sans cycle de vie** (donc le jeton OVH actuel suffit : ses règles couvrent `region/*` et `user/*`). L'utilisateur S3 liste, écrit et lit ; `s3:DeleteObject`, la suppression du bucket et la reconfiguration du versioning sont refusés explicitement. Pas de `s3:RestoreObject` : absent de la liste des actions d'OVH. Une restauration se demande avec la clé d'administration ([runbook](../../docs/runbooks/restaurer-films-froids.md)).

```bash
mise run tofu media_cold_storage init
mise run tofu media_cold_storage plan
mise run tofu media_cold_storage apply
mise exec -- tofu -chdir=tofu/media_cold_storage output -raw rclone_access_key   # SOPS media_cold_bucket_access_key_id
mise exec -- tofu -chdir=tofu/media_cold_storage output -raw rclone_secret_key   # SOPS media_cold_bucket_secret_access_key
```

## Tourner la clé

`mise run tofu media_cold_storage apply -replace=ovh_cloud_project_user_s3_credential.rclone`, recopier les deux sorties dans SOPS, puis `ansible-playbook nas.yml --tags media_cold`, hors d'un envoi.

Tests : `mise run tofu-test` (providers mockés).
