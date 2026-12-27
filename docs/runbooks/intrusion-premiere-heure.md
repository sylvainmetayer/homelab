# Intrusion supposée : la première heure

Prolonge [jeton-piege.md](jeton-piege.md) (les alertes, « est-ce moi ? », les journaux à lire sur l'hôte, le jeton brûlé) sans le répéter. Ici : quoi couper, quoi garder, quoi reconstruire, quoi faire tourner, dans quel ordre.

## Symptôme

Une alerte sans explication :

- jeton piège ;
- connexion SSH que Sylvain ne reconnaît pas (Telegram, rôle `ssh_login_notify`) ;
- « Clé de CI utilisée hors déploiement » ([ci_key_audit](../../ansible/roles/ci_key_audit/README.md)) ;
- processus ou fichier inconnu ;
- sauvegarde qui échoue sans raison.

## Diagnostic

1. Noter l'heure de la **première** trace, pas celle de l'alerte : l'archive saine et la fenêtre des snapshots en dépendent.
2. Quel hôte, quel compte ? `sylvain` a `sudo` sans mot de passe ([ADR 0028](../adr/0028-cle-ssh-de-ci-root.md)) : **une session `sylvain` est une session root**. Un conteneur seul touché, sans sortie du conteneur, est un cas plus léger.

```mermaid
flowchart TD
    A[Alerte sans explication] --> B[Noter l'heure de la première trace]
    B --> C[1. Isoler sans éteindre]
    C --> D[2. Garder les traces]
    D --> E{Accès sylvain ou root ?}
    E -->|oui| F[3. Reconstruire depuis une archive antérieure à la première trace]
    E -->|conteneur seul| G[Nettoyer, règle de jeton-piege.md]
    F --> H[4. Secrets à tourner, après l'isolement]
    G --> H
    H --> I[5. Dépôts Borg intacts ? limite de 9 jours]
    I --> J[6. Clé de CI suspecte ? couper le déploiement]
    J --> K[7. Flip Planning touché ? prévenir le responsable du traitement]
```

## Réparation

### 1. Isoler sans éteindre

Éteindre efface la mémoire et les connexions ouvertes. On coupe le réseau, on laisse tourner. Se connecter par la **console** (Proxmox, Hetzner, écran), pas en SSH avec un agent transféré.

- **VM docker** : exporter avant de couper (étape 2) : VictoriaLogs y reçoit les journaux de tous les hôtes, et la couper les arrête. Puis :
  ```bash
  qm config 100 | grep net0
  qm set 100 --net0 <la ligne sans le préfixe net0:>,link_down=1
  ```
- **LXC newt** (plus d'accès à la maison ni de CI) :
  ```bash
  pct config 200 | grep net0
  pct set 200 --net0 <la ligne sans le préfixe>,link_down=1
  ```
- **Pi, NAS, hôte Proxmox** : débrancher le câble réseau (l'hôte Proxmox, c'est aussi la VM et le LXC).
- **Pangolin** : pas de coupure, c'est l'entrée de tout.
  - SSH : `sudo ufw insert 1 deny from <IP>` (un `deny` simple s'ajoute **après** les `allow` et ne bloque rien).
  - 80/443 : les ports publiés par Docker contournent ufw. Utiliser `docker exec crowdsec cscli decisions add --ip <IP> --duration 24h` (le bouncer ne couvre que `websecure`) ou le pare-feu de la console Hetzner.
- **flip** : pas d'IP publique, détacher du réseau privé dans la console Hetzner (à vérifier).
- **demo-planning** (VPS netcup) : SSH n'est ouvert qu'à Pangolin, le web passe par son Newt (sortant) ; couper depuis la console netcup (éteindre le VPS) ; la démo est fictive, Guestroll tient des photos d'invités (à vérifier : prévenir l'organisateur d'un événement en cours).

### 2. Garder les traces, avant toute reconstruction

- **VictoriaLogs** (`logs.sylvain.cloud`, VM docker) : 30 jours, plafonné à 5 Gio, **sans sauvegarde**. Exporter la fenêtre utile de chaque hôte (requête LogsQL du genre `host:pangolin _time:3d`, syntaxe valide d'après la doc VictoriaLogs, envoyée à `/select/logsql/query` comme le fait `ci_key_audit` ; l'export complet d'un hôte n'a pas été essayé). Un intrus root sur la VM peut effacer ou falsifier ces lignes.
- **Journal de l'hôte** : `-t canary`, `-u ssh`, `-t ssh-login-notify`, `_COMM=sudo` ([jeton-piege.md](jeton-piege.md)). Il est plafonné (rôle `host_tuning`) : le copier maintenant. Pangolin : aussi le journal d'accès de Traefik, `/opt/pangolin/config/traefik/logs`.
- **État vivant** (commandes Linux usuelles, hors dépôt) : `last -F`, `loginctl list-sessions`, `ps -ef --forest`, `ss -tupn`, `docker ps -a`, `systemctl list-timers`, les `authorized_keys` de `sylvain` et de root. Copier la sortie vers le poste, tirée par le poste, jamais poussée depuis l'hôte.
- **Disque**, VM ou LXC :
  ```bash
  vzdump <id> --storage nas-backup --mode snapshot --compress zstd --prune-backups keep-all=1 --protected 1
  ```
  - **Sans `keep-all=1`**, le `keep-last=2` du storage élague une archive saine.
  - **Sans `--protected 1`**, le job de 21:00 (`keep-last=2`) élague celle-ci dans les deux nuits.
  - ~50 Gio pour la VM.
- **Disque**, Hetzner : snapshot du serveur dans la console ; pour Pangolin, convertir une image « Backups » en snapshot d'abord ([reconstruction-pangolin.md](reconstruction-pangolin.md)).
- **Disque**, Pi : SSD cloné depuis un autre poste, éteint à ce moment-là seulement.

### 3. Reconstruire ou nettoyer

Accès en `sylvain` ou en root : **reconstruire** (règle de jeton-piege.md). Les données reviennent de Borg, d'une archive **antérieure à la première trace** (7 quotidiennes, 4 hebdomadaires, 6 mensuelles, 1 annuelle).

- **Pangolin** : [reconstruction-pangolin.md](reconstruction-pangolin.md), depuis Borg et non l'image Hetzner.
- **flip** : `tofu/pangolin` (serveur), `flip.yml`, bases depuis `backup/flip/*`.
- **demo-planning** : [reconstruction-demo-planning.md](reconstruction-demo-planning.md) (VPS netcup, base de Guestroll depuis `backup/demo-planning/*`, bucket S3 à garder tel quel : versionné).
- **VM docker** : **pas depuis vzdump** (l'archive peut porter l'intrus). Tofu, `docker.yml`, Borg appli par appli ([hote-proxmox-mort.md](hote-proxmox-mort.md), C).
- **LXC newt** : recréé par Tofu, sa clé d'hôte dans `ansible/known_hosts`, puis `00-setup.yaml --limit newt-lxc -e ansible_user=root`, puis `lxc.yml` ; rien à restaurer.
- **Pi** : [pi-mort.md](pi-mort.md).
- **NAS, hôte Proxmox** : à la main ([disque-nas-mort.md](disque-nas-mort.md), [hote-proxmox-mort.md](hote-proxmox-mort.md)).

### 4. Secrets à faire tourner

Après l'isolement, pas avant (l'intrus relirait les nouveaux). Créer le nouveau, basculer, vérifier, puis révoquer l'ancien ([rotation-des-secrets.md](rotation-des-secrets.md)). Dans cet ordre :

1. **Les accès** : clés SSH et `host_user_password_hash` si une clé a pu fuir ([perte-cle-ou-poste.md](perte-cle-ou-poste.md)) ; la clé de CI (étape 6).
2. **Les jetons de fournisseurs lisibles depuis l'hôte ou par la CI** : ceux du fichier Ansible (rapport des coûts Hetzner, clé OVH du Traefik du NAS…).
   - Ceux du fichier racine (Hetzner, OVH, S3 des states, Proxmox) : tout ce fichier a séjourné dans l'ancien state en clair de `pangolin_config` (versions à purger, « Clés S3 des states » de la rotation).
   - À tourner si la clé age, le poste ou l'accès au bucket des states est en cause, ou si ces versions n'ont pas encore été purgées.
3. **Le tunnel** de l'hôte : ses identifiants Newt (« Identifiants Newt »), `pangolin_api_key` et `pangolin_root_api_key` (elle crée des fournisseurs d'identité : un IdP ajouté ouvrirait le mur) si Pangolin a été touché.
4. **Les secrets d'appli de l'hôte** (ce que ses `compose.yaml` et `.env` contenaient), clés de session comprises : tout le monde est déconnecté.
5. **Les sauvegardes** : l'hôte reconstruit génère sa clé, `backup.yaml` la dépose chez son sous-compte à la place de l'ancienne. `backup_passphrase` en dernier, sur incident seulement (`borg key change-passphrase`, dépôt par dépôt).
6. Les jetons pièges brûlés ([jeton-piege.md](jeton-piege.md)).

Rien à merger qui déploie tant que la clé de CI est suspecte. Chaque rotation met à jour `secrets/secrets-rotation.yaml`.

### 5. Les dépôts Borg sont-ils intacts ?

Depuis le poste, par le sous-compte en lecture seule `restore-test` (clé et paramètres : « Diagnostic » de [reconstruction-pangolin.md](reconstruction-pangolin.md)), dépôt `ssh://<user>@<server>:23/./<hôte>/<app>` :

```bash
borg list --bypass-lock --last 10 <dépôt>
borg info --bypass-lock <dépôt>     # une chute de taille = un effacement
```

- Attendu : une archive par nuit jusqu'à la veille, 7/4/6/1 au total.
- Des archives manquantes, un dépôt vide ou introuvable : un hôte avec sa clé peut supprimer et élaguer ses propres dépôts.
- Une archive écrite **après** la première trace n'est pas fiable.
- Le test de la CI (1er et 15 du mois) ne remplace pas ce contrôle.

**La limite de temps est de 9 jours** : la Storage Box garde 9 snapshots quotidiens (03:00 UTC, après borgmatic), qu'aucun sous-compte ne peut effacer. Plus ancien, un effacement ne se prouve ni ne se défait.

- Restauration d'un snapshot depuis le compte principal (`ls -a` doit y montrer `.zfs`, épinglé par `zfs_enabled` dans `tofu/pangolin/storage_box.tf`) : procédure au point 7 de [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md), jouée à blanc jusqu'à la preuve de la copie (la remise en place, sur un dépôt d'essai seulement).
- **Ne pas « revenir » à un snapshot sur toute la Storage Box** (le « Rollback » de la console) : cela écraserait les sauvegardes plus récentes de tous les hôtes.
- Lire `.zfs/snapshot/<snapshot>/backup/<hôte>/<app>` en lecture seule et n'en recopier que le dépôt effacé.

### 6. La clé de CI (ADR 0028)

Elle donne root (`sudo` sans mot de passe) sur docker, pi, flip, pangolin, newt-lxc et demo-planning (ce dernier par le rebond de Pangolin), ni sur le NAS ni sur l'hôte Proxmox, et le tunnel OLM ouvre le réseau de la maison. Avec la clé age `github-actions`, elle lit tout **`secrets/ansible.sops.yaml`** (secrets d'appli, `backup_passphrase`), pas le fichier racine. Elle n'est lisible que d'un run sur `main`, mais du code malveillant dans le job ou un push sur `main` suffit ; `ci_key_audit` ne signale qu'après coup.

Si elle est suspecte :

1. Désactiver le workflow `deploy-docker-app.yaml` (onglet Actions de GitHub).
2. Refaire ses secrets (clé SSH, clé age, identifiants OLM) : « Refaire les secrets de la CI » de [deploiement-ci-casse.md](deploiement-ci-casse.md) et « Clé age de la CI » de [perte-cle-ou-poste.md](perte-cle-ou-poste.md).
3. Rejouer `00-setup.yaml` hôte par hôte (les clés y sont exclusives : l'ancienne part).
4. Réactiver le workflow.

### 7. Prévenir les utilisateurs de Flip Planning

Flip Planning garde les données des personnes planifiées. Prévenir **dès que** flip, sa base ou `backup/flip/*` a pu être lu, ou Pangolin (il voit le trafic en clair), ou la clé de CI : sans attendre d'être sûr.

- **D'abord le responsable du traitement** (l'organisateur, `flip_planning_legal_responsable_traitement`, dans SOPS, pas dans le dépôt), tout de suite.
  - Il évalue le risque et notifie la CNIL, sauf si la violation est improbable de présenter un risque pour les personnes (72 h après en avoir eu connaissance, RGPD art. 33), et avertit les personnes si le risque est élevé (art. 34).
  - Sylvain héberge : son statut de sous-traitant est à vérifier au contrat (art. 33, al. 2 du RGPD : le sous-traitant notifie le responsable « dans les meilleurs délais »).
- **Les utilisateurs**, par lui ou avec lui : ce qui est su, ce qui ne l'est pas, ce qu'ils doivent faire. Sans délai si le service est coupé ou le planning modifié pendant un événement ou une collecte de disponibilités.
- Tourner les secrets de flip déconnecte tout le monde : le dire avant.
- Démo et vitrine (données fictives) : personne à prévenir.

## Vérification

- L'ancien accès ne marche plus (clé refusée, jetons révoqués) ; chaque hôte reconstruit a sa ligne dans `ansible/known_hosts` ([cle-hote-ssh-changee.md](cle-hote-ssh-changee.md)).
- Test volontaire des pièges ([jeton-piege.md](jeton-piege.md)), moniteurs Uptime Kuma verts dont « Clé de CI : contrôle », sauvegarde de la nuit réussie.
- Rotations datées ; heure de la première trace, copies et décisions notées hors du dépôt public.

## Prévention

- Le risque de la clé de CI est accepté (ADR 0028) : cette page limite les dégâts, elle ne l'empêche pas.
- Les journaux de tous les hôtes n'ont qu'une copie, sur la VM docker, sans sauvegarde : si elle tombe en premier, les preuves tombent avec. Chantier non fait, à décider.
