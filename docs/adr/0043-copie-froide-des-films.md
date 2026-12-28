# 0043. Copie froide des films et séries chez OVH Cold Archive, chiffrée côté NAS

- **Statut** : acceptée (Sylvain garde les deux copies, kDrive et OVH, le 26/12/2026)
- **Date** : 2026-12-26

## Contexte

Les films et séries du NAS (`media/films` et `media/series`, 928 fichiers, 519 Go) sont la seule donnée importante sans copie hors de la maison : RAID 1 et instantanés Btrfs seulement, pas de Borg (trop gros pour la Storage Box), pas dans kDrive (déjà plein à 86 %). Un sinistre de la maison les ferait perdre (matrice des données, trou 1).

## Décision

Une copie chiffrée dans **OVH Object Storage, classe Cold Archive** (classe S3 `DEEP_ARCHIVE`, EU-WEST-PAR, la seule région qui l'offre), envoyée chaque nuit à 05:00 par le rôle `media_cold` (`nas.yml`).

- **Chiffrée avant de partir** : un remote rclone `crypt` (contenus et noms de fichiers) au-dessus du S3. OVH ne voit que des octets ; le mot de passe et le sel sont dans SOPS, et doivent aussi être dans KeePass.
- **Jamais de suppression** : `rclone copy --size-only`. Un film remplacé (taille différente) est renvoyé et l'ancien reste comme ancienne version ; `--immutable`, écarté, aurait mis le moniteur au rouge chaque nuit jusqu'à une action à la main. La clé S3 ne peut de toute façon rien supprimer (`tofu/media_cold_storage`). Un objet est facturé 180 jours au moins, supprimé ou écrasé compris : une suppression ne rend rien.
- **Bucket versionné, sans cycle de vie** : le versioning garde l'original si une clé volée en écrasait un (elle ne peut supprimer aucune version) ; la ressource de cycle de vie obligerait à renouveler le jeton OVH de Tofu et n'est pas nécessaire, les objets partant directement dans la classe.
- **Restauration demandée à OVH** (console ou `aws s3api restore-object` avec la clé d'administration du projet), jusqu'à 48 h d'attente, puis `rclone copy` dans l'autre sens. La clé de rclone n'a pas `s3:RestoreObject` : l'API de policy d'OVH refuse toute policy contenant une action qu'elle ne liste pas, et celle-ci n'y est pas.
- **Timer coupé** tant que le premier envoi n'est pas fait à la main : 1,15 To envoyés en moins de six heures le 28/12/2026, 6 675 fichiers sur 6 675 comparés (tailles), timer allumé le même jour.
- **Tout le dossier `media`** depuis le 28/12/2026 (demande de Sylvain), au lieu des seuls films et séries : musique, livres et clips (18 Go) ont ainsi une copie de plus que Borg. Restent dehors les dossiers de passage et MediaManager (`media_cold_excluded_folders`), puisqu'un envoi ne se retire pas.

## Alternatives écartées

- **kDrive seul** : `Videos/` en garde déjà 502 Go sur 519 (mêmes tailles, relevé du 26/12/2026), mais copie faite une fois et pas tenue à jour, et kDrive est plein à 86 % ; gardée en plus, pas à la place.
- **Storage Box (Borg)** : ne tient pas à côté du reste.
- **Une classe S3 moins froide** (Standard ou Active Archive) : dix à cinquante fois plus chère pour une copie qu'on ne lira qu'après un sinistre.
- **`rclone sync` ou suppression des fichiers retirés de la source** : une suppression par erreur ou par un rançongiciel sur le NAS se propagerait ; et 180 jours restent facturés de toute façon.
- **Comparer les dates (comportement par défaut)** : un `touch`, ou une date que Jellyfin change, ferait réécrire l'objet en entier (un objet archivé ne se met pas à jour en place), donc 180 jours de plus pour rien. `--size-only` l'évite ; le revers est qu'un fichier changé sans changer de taille n'est pas vu.

## Conséquences

- Bon : un sinistre de la maison ne perd plus les films ; environ 2,20 € TTC par mois (1,15 To à 0,00000228 €/Gio/h HT), environ 19 € pour tout récupérer.
- Mauvais : récupérer un film prend jusqu'à 48 h et demande la clé d'administration d'OVH et le mot de passe du crypt ; ni l'un ni l'autre ne doit être perdu.
- Mauvais : aucune relecture de la copie : `rclone check --size-only` ne compare que les tailles ; `cryptcheck` et la lecture d'un objet archivé ne sont pas utilisables sans restauration.
- Mauvais : un film remplacé par une meilleure version est facturé deux fois, l'ancienne version restant dans le bucket.
- Neutre : même projet OVH que les autres buckets : la perte du projet emporte la copie (comme pour Guestroll).

## Liens

- `ansible/roles/media_cold/README.md`, `tofu/media_cold_storage/README.md`, [restaurer-films-froids.md](../runbooks/restaurer-films-froids.md), [matrice des données](../matrice-des-donnees.md).
