# Reconstruction du VPS demo-planning (démo de Flip Planning et Guestroll)

**Joué en partie le 25/12/2026**, étapes 5 et 7 à 9, sur une [copie jetable](#exercice-copie-jetable) : 12 min 30, serveur loué compris. Jamais joués : tout ce qui touche à netcup, à Pangolin et à la clé de sauvegarde (étapes 1 à 4, 6, 10, 11 ; voir [runbooks/README](README.md#jamais-joues)). Ce runbook est écrit d'après `ansible/demo-planning.yml`, `ansible/host_vars/demo-planning/`, les README des rôles `guestroll` et `flip_planning_demo`, les [ADR 0038](../adr/0038-demo-planning-publique.md) et [0039](../adr/0039-guestroll-sur-demo-planning.md) et sur [reconstruction-flip.md](reconstruction-flip.md), l'hôte le plus proche. Ce qui n'est pas appuyé par le code est marqué « à vérifier ».

Différences avec [reconstruction-flip.md](reconstruction-flip.md) : un VPS **netcup** commandé à la main (ni Tofu ni image de reprise), une IP publique gardée dans SOPS, un Borg qui ne porte **que la base de Guestroll**, et une démo qui ne se restaure pas : elle se refabrique.

```mermaid
flowchart TD
    A[demo-planning perdu] --> B{Pangolin debout ?}
    B -->|non| RP[reconstruction-pangolin.md d'abord]
    B -->|oui| C[1 VPS netcup, 2 IP dans SOPS, 3 clé d'hôte, 4 compte sylvain]
    C --> D[5 playbook : egress, setup, 6 backup.yaml]
    D --> E[7 base de Guestroll depuis Borg, 8 Guestroll]
    E --> F[9 démo : dump de référence, 10 SMTP netcup]
    F --> V[Vérification]
```

## Ce que porte l'hôte, ce qui est perdu

| Quoi | Où | Après la perte de l'hôte |
|---|---|---|
| Guestroll : base SQLite (albums, comptes, qui a envoyé quoi) | Borg, dépôt `guestroll` du sous-compte Storage Box `demo-planning` : **seule sauvegarde de l'hôte** | revient de la dernière nuit ; les envois d'après sont perdus de la base |
| Guestroll : photos, vidéos, logos, messages vocaux | bucket S3 d'OVH, **versionné** (`tofu/guestroll_storage`) | **intacts** : le bucket n'est pas touché. Sans leur ligne en base (envois d'après la dernière sauvegarde), ils y restent sans album |
| Guestroll : `data/incoming` (envois en cours) et fichiers temporaires | disque de l'hôte, exclus de Borg | perdus (un envoi en cours est à refaire) |
| Démo de Flip Planning | base remise au dump de référence toutes les 30 min, **aucune sauvegarde** (ADR 0038) | rien de réel ne se perd (données fictives) ; le **dump de référence** est fabriqué sur l'hôte (`dump.sh`, jamais dans Borg ni ce dépôt) : à refaire, la démo ne démarre pas sans |
| Secrets (`demo_planning_*`, clés du bucket, `backup_passphrase`) | `secrets/ansible.sops.yaml` | non touchés |

Sans `backup_passphrase`, aucun dépôt ne s'ouvre ([sauvegarde-et-restauration.md](sauvegarde-et-restauration.md)). Préalables communs (poste, clé age, SOPS, sous-module) : étage 1 de [perte-totale-maison.md](perte-totale-maison.md).

Un événement Guestroll en cours change l'urgence : la démo peut attendre, pas Guestroll. L'ordre ci-dessous restaure Guestroll d'abord (étapes 7 et 8), la démo ensuite (9).

## Symptôme

`mise run ssh_demo` échoue et la console netcup ne montre plus d'hôte utilisable (disque corrompu, compromission, VPS supprimé ou résilié), ou `guestroll.sylvain.cloud` et `demo-planning.sylvain.dev` répondent 503 (Newt du site `demo-planning` hors ligne) sans que l'hôte réponde. Un hôte qui répond mais dont un service est tombé relève de [appli-en-panne.md](appli-en-panne.md).

## Diagnostic

- **Pangolin doit être debout** : l'hôte lui doit son SSH (rebond, ufw n'ouvre le port 22 qu'à son IP), son Newt et son trafic web. Sinon d'abord [reconstruction-pangolin.md](reconstruction-pangolin.md).
- Vérifier qu'il y a une archive récente avant de détruire quoi que ce soit, depuis un autre hôte avec le sous-compte en lecture seule `restore-test` ([méthode](sauvegarde-et-restauration.md#lire-un-depot-depuis-un-autre-hote-sous-compte-restore-test)) : le dépôt est `ssh://<user>@<server>:23/./demo-planning/guestroll` (le sous-compte de l'hôte, lui, a pour racine `backup/demo-planning` : `…/./guestroll`, `backup_storage_box_url` + `guestroll_backup_borgmatic_target`), `borg list --bypass-lock`. Les archives s'appellent `guestroll-AAAA-MM-JJThh:mm:ss` (`archive_name_format` du modèle borgmatic).
- Intrusion supposée : [intrusion-premiere-heure.md](intrusion-premiere-heure.md) d'abord ; l'archive à restaurer est **antérieure à la première trace**.
- Console netcup : seul accès hors réseau (mode secours, écran).

## Réparation

1. **Recréer le serveur** (console netcup, rien dans Tofu) : réinstaller le VPS existant (Debian 13) ou en commander un autre (VPS Lite 1, 2 vCPU, 4 Go, [ADR 0038](../adr/0038-demo-planning-publique.md)). Réinstaller garde l'IP (à vérifier : la conserve-t-il ?) ; sinon l'ancienne IP est à libérer et la nouvelle va dans SOPS (étape 2).

2. **IP dans SOPS**, jamais dans ce dépôt public : clé `demo_planning_ansible_host` de `secrets/ansible.sops.yaml` (sous-module `secrets/` : commit poussé dans `homelab-secrets`, puis montée du sous-module ici par PR). `mise run ssh_demo` et `host_vars/demo-planning` la lisent. Une nouvelle IP ne change rien à ufw (l'entrée ouvre l'IP de **Pangolin**).

3. **Clé d'hôte** : relever l'empreinte **sur l'hôte** (console netcup, `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`), **jamais par `ssh-keyscan`** ; `ansible/known_hosts` est strict (`StrictHostKeyChecking=yes`, rebond compris). Remplacer la ligne `demo-planning` (le nom, pas l'IP : `HostKeyAlias`) et le commentaire d'empreinte en tête du fichier, comme dans [cle-hote-ssh-changee.md](cle-hote-ssh-changee.md). La PR se merge **après** la reprise (étape 11).

4. **Compte `sylvain`** : en root sur le VPS, par la console ou une première connexion, créer `sylvain` (sudo sans mot de passe, clé `keys/perso.pub`). Le rôle `security` ferme ensuite root et les mots de passe côté SSH (en-tête de `demo-planning.yml`, étape 2).  `python3-apt` s'installe seul (un `pre_task` du playbook).

5. **Base de la machine** (filtre de sortie avant Docker, Docker, sécurité, clé de root pour Borg), depuis `ansible/` :

   ```bash
   mise run ssh_demo                                        # le rebond marche, la clé d'hôte est connue
   ansible-playbook demo-planning.yml --tags egress,setup --check --diff   # puis sans --check
   ansible-playbook 00-setup.yaml --limit demo-planning     # paquets de base (en-tête du playbook)
   ```

   `demo-planning.yml` ne se lance **jamais** par la CI : à la main, ici comme pour une mise à jour. `--tags egress,setup` pose le filtre `demo_egress` (SSH sortant vers la Storage Box, bucket S3, SMTP d'Infomaniak), Docker avec ses résolveurs fixes, `host_tuning`, `security`, `borgmatic` (la clé de root) et le Newt, qui reprend les identifiants du site `demo-planning` lus dans le state de `pangolin_config` et se reconnecte seul. Le site Pangolin existe toujours : pas de `tofu apply`.

6. **Autoriser la nouvelle clé de root chez le sous-compte** :

   ```bash
   ansible-playbook backup.yaml    # refuse tout si la clé d'un hôte manque : à limiter si besoin
   ```

   Comme pour flip ([reconstruction-flip.md](reconstruction-flip.md), étape 3) : `-e '{"backup_storage_box_hosts": ["demo-planning"]}'`, détail dans [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md), « Clé non autorisée ».

7. **Restaurer la base de Guestroll depuis Borg, avant son premier démarrage** (moins de 10 s). Sa configuration borgmatic se pose seule, sans démarrer l'appli :

   ```bash
   ansible-playbook demo-planning.yml --tags backup
   ```

   Aller au bout de l'étape 8 avant 01:00 : la sauvegarde de la nuit partirait sinon d'un hôte sans base (elle échoue tant que `/opt/apps/guestroll/data` n'existe pas, mais archiverait un dossier vide s'il existe). En cas de doute, `systemctl mask --now borgmatic.timer`, à démasquer ensuite. Puis, en root sur l'hôte :

   ```bash
   bm=/root/.local/bin/borgmatic; cfg=/etc/borgmatic.d/guestroll.yaml
   $bm list --config $cfg                                   # la dernière archive a la bonne date
   mkdir -p /root/restore
   $bm extract --config $cfg --archive latest --path var/lib/borgmatic-sqlite/guestroll --destination /root/restore
   b=/root/restore/var/lib/borgmatic-sqlite/guestroll/opt_apps_guestroll_data_guestroll.db
   sqlite3 $b 'PRAGMA integrity_check'                      # ok
   install -d -o sylvain -g sylvain -m 0700 /opt/apps/guestroll /opt/apps/guestroll/data
   install -o sylvain -g sylvain -m 0600 $b /opt/apps/guestroll/data/guestroll.db
   sudo -u sylvain sqlite3 /opt/apps/guestroll/data/guestroll.db 'PRAGMA journal_mode=WAL'
   rm -r /root/restore
   ```

   Le propriétaire compte : le conteneur tourne sous l'utilisateur du déploiement, sans capacité, et ne pourrait pas écrire dans une base `root:root`. Le mode WAL aussi : la copie sort en `journal_mode=delete`, et le hook de sauvegarde, qui choisit d'après ce mode, passerait à `.backup`, qui ne finit jamais sur une base écrite sans cesse (README du rôle `borgmatic`).

   `compose.yaml` et `.env` sont reposés par le rôle à l'étape suivante : ne pas les recopier de l'archive. `ADMIN_PASSWORD` et `SESSION_SECRET` se dérivent de `app_secrets_seed` (SOPS) : inchangés, les sessions restent valables.

8. **Guestroll**, une fois la base en place :

   ```bash
   ansible-playbook demo-planning.yml --tags guestroll
   grep guestroll.db /etc/borgmatic.d/guestroll.yaml     # la base est vue : copie cohérente, fichier vivant exclu
   ```

   Ici un seul passage suffit : le rôle `borgmatic` ne repère `guestroll.db` qu'au déploiement, et elle existe déjà (étape 7). Le second passage du premier déploiement (README du rôle `guestroll`, « Premier démarrage », étape 4) ne sert que si la base a été créée par le premier démarrage ; si le `grep` ne trouve rien, rejouer `--tags guestroll` (la CI ne rejoue jamais ce playbook), sans quoi la copie vivante part telle quelle dans Borg et le test de restauration échoue. Le bucket n'est pas touché : les clés `guestroll_bucket_*` de SOPS sont inchangées.

9. **Les démos de Flip Planning et d'Ardoise.**

   ```bash
   ansible-playbook demo-planning.yml --tags demo_planning   # l'instance, une fois l'image de production publiée (pas `app` : il rejouerait aussi Guestroll)
   ansible-playbook demo-planning.yml --tags flip_planning_demo  # filtre et timer de remise à zéro
   ansible-playbook demo-planning.yml --tags demo_ardoise    # demo-ardoise.sylvain.dev (ADR 0042), données inventées, rien à restaurer
   ```

   Puis fabriquer le dump de référence sur l'hôte, **hors des remises à zéro de :00 et :30 et d'un événement Guestroll** (une seconde JVM et un calcul de 40 s sur 2 vCPU qui n'en ont pas à perdre) : `/opt/apps/demo_planning_reset/dump.sh <version>`, la version de l'image déployée (`flip_planning_image_release`, par exemple `7.0.0`, 1 min 25, sauf si l'entrée `flip_planning` de `demo-planning.yml` épingle son propre `flip_planning_image` : `dump.sh` refuse une image `main`, retirer l'épingle d'abord ; `ansible/roles/flip_planning_demo/README.md`, « The reference dump »), puis `systemctl --user start demo-planning-reset` pour la mettre en place sans attendre la demi-heure. Sans dump, `reset.sh` échoue avant d'arrêter quoi que ce soit : la démo ne se remet pas à zéro. Jamais le jour d'un événement : la couper à la main (étape 12).

   Les agents de supervision (Beszel, journaux) sont aussi à reposer : `ansible-playbook demo-planning.yml --tags monitoring`. L'hôte est déjà connu du hub Beszel et de vmauth (leur entrée n'a pas bougé) ; pour un hôte jamais déclaré, `docker.yml --tags beszel,victoria_logs` d'abord (en-tête de `demo-planning.yml`).

10. **SMTP sortant de netcup** : netcup bloque le SMTP sortant par défaut, et ne l'a levé pour ce VPS que le **06/12/2026** (sur demande, à faire à la console ou au support netcup). Sur un VPS neuf ou réinstallé, la demande est à refaire : sans elle, les alertes et résumés d'événement de Guestroll (SMTP d'Infomaniak, `mail.infomaniak.com`) partent en erreur. Un `--check` du filtre de sortie ne le voit pas : tester un envoi réel (réglages de Guestroll, test d'envoi). (À vérifier : forme exacte de la demande, délai.)

11. **CI et clé d'hôte** : committer par PR la ligne de `ansible/known_hosts` (étape 3) et la montée du sous-module `secrets/` (étape 2). **Pas de merge qui déploie pendant la reprise** ([perte-totale-maison.md](perte-totale-maison.md#regles-valables-a-chaque-etage)) ; ces deux PR ne déploient rien (`demo-planning.yml` n'est jamais lancé par la CI), mais la clé d'hôte doit être là avant le prochain passage d'Ansible.

12. **Règle du jour d'événement, à garder après la reprise** : le jour d'un événement Guestroll, la démo se coupe à la main pour lui laisser la machine (`systemctl --user stop demo-planning-reset.timer`, puis `dc@demo_planning` et `dc@demo_planning_proxy`), et ne se rejoue jamais `demo-planning.yml` entre les deux (README du rôle `guestroll`, « Le jour d'un événement »). Reconstruire l'hôte un jour d'événement : Guestroll d'abord (étapes 1 à 8), la démo après l'événement.

## Vérification

```bash
cd ansible
mise run ssh_demo
systemctl --user list-units 'dc@*' --state=failed      # vide
sudo nft list table inet demo_egress                   # le filtre de sortie est chargé
curl -sSI https://deb.debian.org | head -1             # HTTPS de l'hôte passe
```

- `https://guestroll.sylvain.cloud/admin` répond derrière le mur Pangolin ; une photo d'un événement existant s'ouvre (la base restaurée et le bucket se retrouvent) ; un lien invité `/e/<slug>` répond sans SSO.
- `https://demo-planning.sylvain.dev` répond et la page `/demo` s'affiche ; le moniteur de la démo est vert (après le dump de référence).
- `https://demo-ardoise.sylvain.dev` répond, sans connexion.
- Le site `demo-planning` est en ligne dans Pangolin ; les moniteurs Uptime Kuma de l'hôte sont verts.
- Le lendemain, le moniteur « Backup » de Guestroll est vert et l'archive contient `var/lib/borgmatic-sqlite` (étape 8). `log_alerts_borgmatic_hosts` (rôle `log_alerts`, `docker, pangolin, pi, flip, nas`) ne nomme pas `demo-planning` : l'y ajouter seulement après cette première nuit, sinon la règle `borgmatic-absent` sonne tant que l'hôte n'a pas écrit une ligne (README du rôle `guestroll`, étape 9).
- `tofu plan` dans `tofu/pangolin_config` ne montre pas de dérive.

## Prévention

- Rejouer l'[exercice](#exercice-copie-jetable) après un changement de `demo-planning.yml` ou une montée majeure de Guestroll.
- Pas d'image ni de sauvegarde du VPS : **Borg est la seule copie de la base de Guestroll**, et le bucket versionné la seule des fichiers. Surveiller le moniteur « Backup » de Guestroll.
- Temps de reprise : 12 min 30 sur la copie jetable ; le vrai y ajoute la commande du VPS, l'IP, la clé d'hôte et la demande SMTP à netcup, non mesurés.
- Mises à jour : [mises-a-jour-hotes.md](mises-a-jour-hotes.md) ; l'hôte se met à jour à la main, hors d'un événement Guestroll.

## Exercice : copie jetable

Mêmes outils et même isolation que [reconstruction-vm-docker.md](reconstruction-vm-docker.md) : serveur `role=drill`, Borg en lecture seule par `restore-test`, sauvegarde masquée, ni Newt ni rapport. En plus, `group_vars/drill` donne à Guestroll de **fausses clés de bucket** : restauré avec les vraies, il pourrait écrire et effacer dans le bucket de production. Quelques centimes. Ne fusionner aucune PR qui déploie pendant ce temps.

1. **Serveur**, de la taille du VPS (2 vCPU, 4 Go) ; le plan ne crée que trois objets :

   ```bash
   ip=$(curl -4 -s https://ifconfig.me)
   mise exec -- tofu -chdir=tofu/pangolin apply -var "drill={enabled=true,name=\"demo-drill\",server_type=\"cpx22\",allowed_ssh_cidrs=[\"$ip/32\"]}"
   mise exec -- tofu -chdir=tofu/pangolin output -raw drill_known_hosts_line > ansible/known_hosts.drill
   ( umask 077; mise exec -- tofu -chdir=tofu/pangolin output -raw storage_box_restore_test_ssh_private_key > "$XDG_RUNTIME_DIR/drill_borg_key" )
   ```

2. **Base** (3 min 40), depuis `ansible/`. Jamais `-e @host_vars/demo-planning/…` : ce fichier porte l'adresse du vrai serveur.

   ```bash
   D="-e drill_target=drill -e drill_source=demo-planning -e docker_drill_key_file=$XDG_RUNTIME_DIR/drill_borg_key"
   ansible-playbook demo-planning.yml $D --tags egress,setup
   ```

   Contrôle, sur la copie, **avant** toute donnée : `nft list table inet demo_egress` n'ouvre aux conteneurs que le DNS et `192.0.2.1` (adresse de documentation, à la place de Pangolin).

3. **Étapes 7, 8 et 9** ci-dessus, chaque `ansible-playbook` avec `$D`.
4. **Contrôler** par l'adresse des conteneurs sur le réseau `newt` : Guestroll `:3000/api/health`, la démo `demo-planning-proxy:8080/`, Ardoise `:8080/status.php`. Le journal de Guestroll dit « S3 bucket NOT usable » : c'est attendu, ses clés sont fausses.
5. **Détruire** : « Destruction » de [reconstruction-vm-docker.md](reconstruction-vm-docker.md#destruction-fait-partie-de-la-procedure).

Résultat du 25/12/2026 : base de Guestroll identique à la production (comptes, événements, 88 photos, messages), les trois applis répondent, remise à zéro de la démo en 9 s. **Non prouvé** : qu'une photo du bucket s'ouvre depuis la base restaurée (la copie n'y a pas accès, exprès).
