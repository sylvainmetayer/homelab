# Copie froide des médias du NAS (OVH Cold Archive)

([ADR 0043](../adr/0043-copie-froide-des-films.md)). Le rôle `media_cold` envoie les nouveaux fichiers de `/volume1/media` (sauf les dossiers de passage et MediaManager) vers `media-froid-sylvain`, chiffrés par rclone (`crypt`). Il faut, pour récupérer : le mot de passe et le sel du crypt (SOPS, et KeePass) et la clé d'administration S3 du projet OVH.

**État** : premier envoi fini le 28/12/2026 (6 675 fichiers, 1,15 To, moins de six heures), tailles comparées, aucune différence. `media-cold.timer` passe chaque nuit à 05:00.

**Refaire un premier envoi** (NAS ou bucket neuf) : `media_cold_timer_enabled: false` dans `host_vars/nas`, `ansible-playbook nas.yml --tags media_cold`, puis sur le NAS, `sudo systemctl start --no-block media-cold.service`, suivi par `journalctl -fu media-cold`. L'unité s'arrête au bout de 12 h ; la relancer reprend où elle en était, les fichiers finis sont sautés. Fini : appliquer le moniteur (`tofu/pangolin_config`), `media_cold_timer_enabled: true` dans `host_vars/nas`, redéployer.

**Envoi coupé net** (panne de courant, délai de 12 h) : les morceaux du fichier en cours restent facturés dans le bucket. Avec la clé d'administration, `aws s3api list-multipart-uploads`, puis `abort-multipart-upload` sur chacun, aucun envoi en cours.

**Film remplacé** : le nouveau est envoyé, l'ancien reste comme ancienne version (facturé, environ 1 centime par mois pour 5 Go). Pour le reprendre : `aws s3api list-object-versions`, puis `--version-id` à la demande de restauration et au téléchargement.

**Un fichier** : `rclone cryptdecode --reverse crypt: films/Film.mkv` donne le nom chiffré ; `aws s3api restore-object --endpoint-url https://s3.eu-west-par.io.cloud.ovh.net --bucket media-froid-sylvain --key <nom chiffré> --restore-request '{"Days":3}'` (clé d'administration) ; attendre jusqu'à 48 h (`head-object` : `ongoing-request="false"`) ; `rclone copy crypt:films/Film.mkv /destination -P`.

**Tout** (~19 €) : `aws s3api list-objects-v2 … --query 'Contents[].Key' --output text | tr '\t' '\n' | while read -r k; do aws s3api restore-object … --key "$k" --restore-request '{"Days":7}'; done`, attendre, `rclone copy crypt: /destination -P`, puis `rclone check /destination crypt: --size-only --one-way`.

Autre copie des films : kDrive, `Videos/` (502 Go sur 1,13 To, faite une fois, pas tenue à jour).

**Essayé le 28/12/2026** sur une chanson de 4 Mo : restauration demandée dans la console OVH (Object Storage → `media-froid-sylvain` → Objets → Restaurer) vers 11 h 25, fichier lisible le 30/12 vers 5 h, soit environ 42 h ; téléchargé et déchiffré depuis le NAS avec la clé de la copie nocturne, empreinte SHA-256 identique à l'original.

Non essayé : la demande par `aws s3api restore-object`, un gros fichier, tout récupérer, et déchiffrer sans le NAS, avec le mot de passe et le sel gardés dans KeePass.
