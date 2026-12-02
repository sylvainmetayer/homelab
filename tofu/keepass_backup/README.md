# tofu/keepass_backup

Bucket S3 OVH du dépôt restic des bases KeePass, utilisé par le rôle Ansible `keepass_backup` des dotfiles
(`sylvainmetayer/dotfiles`, procédures du poste : [docs/runbooks/sauvegarde-keepass.md](../../docs/runbooks/sauvegarde-keepass.md)).
Aucune app du homelab ne s'en sert : la règle « Backups use Borgmatic, not Restic » vise les apps du homelab, pas ce
poste.

| Ressource | Rôle |
|---|---|
| `ovh_cloud_project_storage.keepass_backup` | Bucket `keepass-backup-sylvain`, EU-WEST-PAR (3 AZ), versionné, SSE-OMK, **Object Lock GOVERNANCE 30 jours** |
| `ovh_cloud_storage_object_bucket_lifecycle.keepass_backup` | Versions non courantes des verrous expirées après 1 jour, autres après 120 jours, toutes au plus tôt à la fin de leur rétention Object Lock (30 jours), multipart abandonnés après 7 jours |
| `ovh_cloud_project_user.writer` + credential + policy | Clé du poste : lecture, écriture, suppression des seuls `locks/*`, refus explicite des suppressions de données et de versions, du contournement de la rétention et de la reconfiguration du bucket |
| `ovh_cloud_project_user.admin` + credential + policy | Clé d'administration, jamais sur le poste (KeePassXC, et le state chiffré) : prune annuel, lecture des versions |

Object Lock ne s'active qu'à la création : le désactiver ou changer le nom du bucket recrée le bucket.

## Vérifié le 24/10/2026, avec restic 0.19.1

restic fonctionne avec l'Object Lock d'OVH : `init`, `backup`, `check`, `restore` (9 bases identiques). Avec la clé
writer, un `DeleteObject` sur `data/*` est refusé (403), avec ou sans `versionId`, comme le contournement de la
rétention ; même la clé admin ne peut pas détruire une version encore verrouillée ; les verrous `locks/*` se suppriment.

Deux limites de l'API OVH, reprises dans le code : elle refuse `s3:DeleteObjectVersion` et `s3:GetObjectVersion` dans
une policy (`DeleteObject` et `GetObject` couvrent les versions), et `expired_object_delete_marker` dans une règle de
cycle de vie filtrée. Une policy toute neuve peut mettre quelques minutes à s'appliquer.

## Migration du cycle de vie vers l'API v2 (ovh 2.26.0)

**Faite le 02/12/2026** (#1724, #1733, #1734) ; gardée pour mémoire : les étapes ci-dessous ne sont plus à jouer (sans le bloc `removed`, un `state rm` oublié
ferait détruire les règles du bucket au plan suivant). Deux pièges vus en route : une règle d'accès OVH
ne porte pas `/v2` (sinon 403), et un filtre `prefix = ""` n'est pas renvoyé par l'API (différence permanente au plan).

`ovh_cloud_project_storage_object_bucket_lifecycle_configuration` (API v1) est dépréciée ; la ressource
`ovh_cloud_storage_object_bucket_lifecycle` (API v2) la remplace avec les mêmes règles (statuts en majuscules). Un bloc
`moved` ne peut pas changer de type de ressource ici, et `import` fait paniquer `tofu test` : la migration se fait au
CLI, dans cet ordre. Le bucket n'est pas touché ; il reste sur `ovh_cloud_project_storage`, déprécié lui aussi et
volontairement laissé de côté (Object Lock : une erreur de traduction le recréerait).

1. Régénérer le jeton de Tofu, dont les règles couvrent maintenant `GET`/`PUT /publicCloud/project/<projet>/storage/object/bucket/<REGION>_<nom>/lifecycle` (la règle ne porte pas `/v2` : écrite avec `/v2`, elle n'accorde rien)
   (`mise exec -- python3 -I .github/scripts/ovh_credentials.py renew`, puis la procédure
   « OVH » de [rotation-des-secrets.md](../../docs/runbooks/rotation-des-secrets.md)).
2. Oublier l'ancienne ressource : sa destruction supprimerait les règles du bucket. Pendant la migration, un bloc
   `removed` (`destroy = false`) dans `storage.tf` l'empêchait même si un apply passait avant cette étape ; retiré une
   fois la migration faite (02/12/2026).
   ```bash
   cd tofu/keepass_backup
   mise exec -- tofu init -upgrade=false
   mise exec -- tofu state rm ovh_cloud_project_storage_object_bucket_lifecycle_configuration.keepass_backup
   ```
3. Importer la nouvelle (`<projet>` = `OVH_CLOUD_PROJECT_ID`). L'identifiant du bucket est supposé `<REGION>_<nom>`
   (`EU-WEST-PAR_keepass-backup-sylvain`) ; s'il est refusé (404), essayer le nom seul, puis corriger `bucket_id`.
   ```bash
   mise exec -- tofu import ovh_cloud_storage_object_bucket_lifecycle.keepass_backup "<projet>/EU-WEST-PAR_keepass-backup-sylvain"
   ```
4. `mise exec -- tofu plan` doit être vide (sinon, ne rien appliquer : lire la différence des règles).

## Apply

Le state est chiffré (`encryption.tf`) : lancer tofu par mise, qui charge `TF_VAR_state_encryption_passphrase`.

```bash
cd tofu/keepass_backup
mise exec -- tofu init
mise exec -- tofu plan
mise exec -- tofu apply
mise exec -- tofu output bucket_owner_id   # ne doit être ni le writer ni l'admin (check owner_is_not_a_backup_user)
```

## Brancher le poste

Copier les valeurs dans le sops des dotfiles (`host_vars/home.sops.yaml`, clé `keepass_backup_restic`) :

```bash
mise exec -- tofu output -raw restic_repository      # repository
mise exec -- tofu output -raw writer_access_key      # access_key_id
mise exec -- tofu output -raw writer_secret_key      # secret_access_key
```

Le mot de passe du dépôt (`password`) est généré par KeePassXC. Il vit dans le sops des dotfiles **et sur papier** :
pas seulement dans KeePassXC, qui est justement ce que ce bucket sauvegarde. Puis, sur le poste : [première
exécution](../../docs/runbooks/sauvegarde-keepass.md#première-exécution).

Ranger `mise exec -- tofu output -raw admin_access_key` et `admin_secret_key` dans KeePassXC (entrée « Sauvegarde KeePass / restic
OVH admin »). Si la base est perdue, la restauration reste possible avec la clé writer (lecture), qui est dans le sops.

## Rétention, une fois par an, avec la clé admin

Dans un sous-shell lancé depuis `/` : `restic` est un shim mise, et depuis ce dépôt il chargerait les `AWS_*` de
`secrets/secrets.sops.yaml` par-dessus la clé admin. Les valeurs sont collées à l'invite (`read -rs`), jamais tapées
sur la ligne de commande : l'historique du shell les écrirait sur le poste.

```bash
(
  cd / && set -a && . ~/.config/keepass-backup/env && set +a    # RESTIC_REPOSITORY, RESTIC_PASSWORD_FILE
  read -rsp 'AWS_ACCESS_KEY_ID admin : ' AWS_ACCESS_KEY_ID; echo
  read -rsp 'AWS_SECRET_ACCESS_KEY admin : ' AWS_SECRET_ACCESS_KEY; echo
  export AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY
  restic forget --tag keepass --keep-within 1y --keep-monthly 24 --keep-yearly unlimited --prune
)
```

Les objets supprimés deviennent des versions non courantes, détruites par le cycle de vie 120 jours plus tard (jamais
avant la fin de leur rétention Object Lock).

## Restaurer un objet écrasé

Avec la clé admin : `aws s3api list-object-versions --bucket keepass-backup-sylvain --prefix <chemin>` puis
`aws s3api get-object --version-id <id>`, endpoint `https://s3.eu-west-par.io.cloud.ovh.net`.
