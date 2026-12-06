# tofu/guestroll_storage

Bucket S3 OVH des fichiers de [Guestroll](../../ansible/roles/guestroll/README.md) (photos, vidéos, logos et messages
vocaux des événements), sur le VPS demo-planning ([ADR 0039](../../docs/adr/0039-guestroll-sur-demo-planning.md)). La
base SQLite n'y est pas : elle reste sur l'hôte, sauvegardée par borgmatic.

| Ressource | Rôle |
|---|---|
| `ovh_cloud_project_storage.guestroll` | Bucket privé `guestroll-sylvain`, EU-WEST-PAR (3 AZ), **versionné**, SSE-OMK, `prevent_destroy` |
| `ovh_cloud_storage_object_bucket_lifecycle.guestroll` | Versions non courantes expirées après 30 jours (`noncurrent_days`), envois en plusieurs morceaux abandonnés après 2 jours, delete markers orphelins retirés |
| `ovh_cloud_project_storage.backup` | Bucket privé `guestroll-backup-sylvain`, même région, SSE-OMK, `prevent_destroy`, **ni versioning ni cycle de vie** : les sauvegardes planifiées de l'appli (un ZIP par nuit de la base et de tous les fichiers, les 3 derniers gardés par Guestroll) |
| `ovh_cloud_project_user.app` + credential + policy | La clé de l'appli : lire, écrire, lister, supprimer dans ces deux buckets seuls ; refus explicite de supprimer le bucket, de toucher au versioning ou au cycle de vie, et de lister les versions |

Pas d'Object Lock, contrairement à `tofu/keepass_backup` : un album clos doit pouvoir être supprimé et l'espace rendu.

## Ce que le versioning protège, et ce qu'il ne protège pas

Les fichiers ne passent pas par Borg : le versioning est leur seule protection.

- Une photo supprimée par l'appli (un invité, un organisateur, un album effacé par erreur) : la suppression ne pose
  qu'un delete marker, la version reste **30 jours**.
- **Pas une clé de l'appli volée** : chez OVH, `s3:DeleteObject` couvre la suppression d'une version dont on connaît
  l'identifiant, et un simple GET rend celui de la version courante (`x-amz-version-id`). Qui tient la clé peut donc
  supprimer pour de bon tout fichier encore visible. Le refus de lister les versions ne lui cache que les versions
  déjà supprimées. Seul un Object Lock ou une seconde copie l'empêcherait (écartés, ADR 0039).
- Le bucket des photos perdu, ou un album effacé depuis plus de 30 jours : la sauvegarde planifiée de l'appli, dans
  le second bucket (trois nuits). Même projet et même clé : elle ne couvre ni la clé volée ni la perte du projet.
- La perte du projet OVH : rien d'autre. Un album qui compte s'exporte (zip, depuis l'admin) après
  l'événement.
- La base perdue sans sauvegarde : les fichiers restent dans le bucket, mais sans leur album ni leur auteur.

## Premier apply

Le cycle de vie est une ressource de l'API v2, que le jeton OVH de Tofu n'ouvre que bucket par bucket
(`LIFECYCLE_BUCKETS` de `.github/scripts/ovh_credentials.py`) : **renouveler le jeton avant le premier plan**, sinon 403.

```bash
mise exec -- python3 -I .github/scripts/ovh_credentials.py renew   # puis la procédure de docs/runbooks/rotation-des-secrets.md
mise run tofu guestroll_storage init
mise run tofu guestroll_storage plan
mise run tofu guestroll_storage apply
```

Puis recopier les deux clés dans `secrets/ansible.sops.yaml` (dépôt `homelab-secrets`), avec leur entrée dans
`secrets/secrets-rotation.yaml` :

```bash
mise exec -- tofu -chdir=tofu/guestroll_storage output -raw app_access_key   # guestroll_bucket_access_key_id
mise exec -- tofu -chdir=tofu/guestroll_storage output -raw app_secret_key   # guestroll_bucket_secret_access_key
```

Les clés SOPS ne portent pas le nom des variables du rôle (`guestroll_s3_*`), qu'elles masqueraient. Une policy toute
neuve peut mettre quelques minutes à s'appliquer.

## Tourner la clé

`mise run tofu guestroll_storage apply -replace=ovh_cloud_project_user_s3_credential.app`, recopier les deux sorties
dans SOPS, puis `ansible-playbook demo-planning.yml --tags guestroll`. Entre les deux, Guestroll ne lit ni n'écrit plus
ses fichiers : hors d'un événement.

## Retrouver un fichier supprimé

Avec une clé qui lit les versions (la clé admin du projet, depuis la console OVH ou `aws s3api`), dans les 30 jours :

```bash
aws s3api list-object-versions --endpoint-url https://s3.eu-west-par.io.cloud.ovh.net --bucket guestroll-sylvain --prefix <clé>
aws s3api delete-object --endpoint-url https://s3.eu-west-par.io.cloud.ovh.net --bucket guestroll-sylvain --key <clé> --version-id <id du delete marker>
```

Supprimer le delete marker rend le fichier ; sa ligne doit encore exister dans la base (sinon restaurer aussi la base,
README du rôle).

## Tests

`mise run tofu-test` (providers mockés) : versioning et chiffrement, cycle de vie, policy limitée au bucket, et le nom
du bucket, la région et l'endpoint égaux à ceux du rôle Ansible et du filtre de sortie de demo-planning.
