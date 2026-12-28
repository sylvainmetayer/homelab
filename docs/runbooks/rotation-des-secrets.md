# Rotation planifiée des secrets

Procédure, pas un incident. Chaque clé des deux fichiers SOPS
(`secrets/secrets.sops.yaml` pour Tofu et mise, `secrets/ansible.sops.yaml`
pour les playbooks) a son entrée dans `secrets/secrets-rotation.yaml` : les
trois vivent dans le dépôt privé `homelab-secrets`, monté en sous-module à
`secrets/` ([ADR 0018](../adr/0018-secrets-depot-prive.md)). Sa nature
(`kind`), la date de sa dernière rotation (`last_rotated`) et le lien vers
ses étapes ci-dessous (`how`). Plus bas, « fichier racine » désigne
`secrets/secrets.sops.yaml`.

| Nature (`kind`) | Quoi | Rotation |
|---|---|---|
| `provider` | jetons d'API cloud et fournisseurs : Hetzner, OVH, S3 des states, Cloudflare, Proxmox, clé API Pangolin | chaque année |
| `application` | clés, jetons et mots de passe d'application, comptes d'administration | tous les deux ans |
| `database` | mots de passe de base Postgres, MariaDB, Redis | sur incident seulement |
| `encryption` | clés qui chiffrent des données (passphrase borg, des states, clés de session, secrets serveur, clé age de la CI) | sur incident seulement |
| `identifier` | identifiants, adresses, IP, mentions légales : pas des secrets | jamais |

## Quoi tourner, dans quel ordre

Une ligne par famille ; l'ordre est celui des sections détaillées, relu
contre le code le 08/12/2026. Règle commune : créer le nouveau, basculer,
vérifier, **puis** révoquer l'ancien ; la date (`last_rotated`) et le bump du
sous-module en dernier.

| Famille | Quand | Ordre en une ligne | Ce qui casse si on se trompe | Détail |
|---|---|---|---|---|
| Jetons de fournisseurs (Hetzner, OVH, S3 des states, Cloudflare, Proxmox, clé API Pangolin, Anthropic, OpenRouter, Infomaniak) | chaque année (`provider`) | nouveau jeton chez le tiers, `sops set`, `plan` Tofu vide ou test de l'usage réel, révocation de l'ancien | révoquer avant de vérifier coupe Tofu, la CI ou la passerelle IA | [Jetons de fournisseurs](#jetons-de-fournisseurs-chaque-annee) |
| Secrets d'appli lus par Ansible (clés MCP, secrets OIDC, comptes d'administration, clé API statique de Pocket ID…) | tous les deux ans (`application`) | nouvelle valeur là où elle est émise, `sops set`, playbook de l'hôte `--tags <rôle>`, vérification, révocation de l'ancienne | l'appli lit l'ancienne valeur jusqu'au playbook ; une clé en deux exemplaires (Pocket ID `static_api_key` dans les deux fichiers SOPS) change des deux côtés ensemble | [Secret d'appli lu par Ansible](#secret-dappli-lu-par-ansible) |
| Mots de passe de base | sur incident (`database`) | `ALTER USER` dans la base **avant** le déploiement | le mot de passe n'est lu qu'à l'initialisation : un déploiement avant l'`ALTER USER` coupe l'appli de sa base | [mot-de-passe-base.md](mot-de-passe-base.md), [section](#mots-de-passe-de-base-sur-incident) |
| Secrets d'appli dérivés de la graine `app_secrets_seed` (33 secrets de 17 rôles) | jamais seuls : ils ne changent qu'avec la graine | `app_secrets_master` existe déjà (tourner `backup_passphrase` ne les change donc pas) ; tourner la graine elle-même : figer d'abord dans SOPS les clés qui chiffrent des données (HealthLog, TREK, OpenPost, Monica 6 ; Open WebUI : voir la table), prévoir les `ALTER USER`, puis changer la graine | données illisibles (HealthLog refuse de démarrer), mots de passe de base désaccordés, sessions et jetons d'API invalidés | [Graine des secrets d'appli](#graine-des-secrets-dappli-app_secrets_seed) |
| Clés de chiffrement d'appli (sessions, secret serveur, `INSTANCE_SECRET_KEY` de Flip Planning, `APP_KEY` de Speedtest Tracker) | sur incident seulement (`encryption`) | sauvegarde Borg verte, procédure de l'appli pour rechiffrer s'il y en a une, `sops set`, playbook du rôle | ce que l'appli a chiffré devient illisible, ou elle refuse de démarrer ; tous les utilisateurs sont déconnectés | [Clés de chiffrement](#cles-de-chiffrement-sur-incident) |
| `backup_passphrase` (passphrase de tous les dépôts Borg ; une seule valeur, `ansible.sops.yaml`) | sur fuite seulement | (0) comparer sans l'afficher `app_secrets_master` et `backup_passphrase` ; (1) `borg key change-passphrase` sur **chaque** dépôt, avec l'ancienne valeur ; (2) `sops set` de la nouvelle, bump ; (3) `tofu/github apply` (environnement `restore-test`) et, pour chacun des sept hôtes sauvegardés (`docker`, `pangolin`, `flip`, `pi`, `nas`, `pve`, `demo-planning`), son playbook avec `--tags backup` (les rôles d'appli y rendent leur configuration borgmatic) ; `nas.yml`, `pve.yml` et `demo-planning.yml` ne tournent jamais en CI : à la main, sinon leurs sauvegardes échouent | valeur SOPS changée avant les dépôts : sauvegardes en échec, test de restauration rouge. **Si `app_secrets_master` vaut encore `backup_passphrase`** (valeur recopiée à sa création, à vérifier), la fuite expose aussi les 33 secrets dérivés : la rotation utile est alors celle de la graine. Procédure jamais jouée | [Clés de chiffrement](#cles-de-chiffrement-sur-incident), [graine](#graine-des-secrets-dappli-app_secrets_seed) |
| Clé `ENCRYPTION_KEY` de Pocket ID (`pocket_id_encryption_key`, `encryption`) | sur incident seulement | sauvegarde Borg de la nuit verte, `encryption-key-rotate --new-key "$NEW"` dans le conteneur, **puis** la clé dans SOPS, puis `pangolin.yaml --tags pocket_id` | clé SOPS changée d'abord : les clés de signature de Pocket ID deviennent illisibles ; le rechiffrement ne se défait pas, d'où la sauvegarde avant | [pocket-id.md](pocket-id.md#3-rotations) |
| Clés age (`perso`, `pro`, `secours`, `github-actions`) | sur perte ou vol ; `secours` testée chaque trimestre | perdue seulement : ouvrir SOPS avec une autre clé, nouvelle clé, remplacer sa ligne dans les **deux** règles de `.sops.yaml`, `updatekeys` puis `rotate` des deux fichiers, commit du sous-module, PR ; volée : tout cela **plus** les secrets que l'ancienne clé ouvrait | sans `rotate`, la nouvelle clé ne protège rien de neuf ; l'historique git reste lisible par l'ancienne clé volée ; `github-actions` : l'apply de `SOPS_AGE_KEY` juste après le merge, sinon le déploiement CI ne déchiffre plus | [Clé age perso perdue](perte-cle-ou-poste.md#cle-age-perso-perdue-pas-volee), [volée](perte-cle-ou-poste.md#cle-age-volee-ou-poste-vole), [CI](perte-cle-ou-poste.md#cle-age-de-la-ci-github-actions-a-changer), [secours](test-cle-secours.md#remplacer-la-cle-secours) |
| Jetons d'accès Pangolin des connecteurs MCP (TREK, Monica 6, HealthLog ; pas dans SOPS) | sur fuite de l'URL ou d'un en-tête, pas d'échéance | `tofu apply -replace` du jeton, relire la sortie, mettre à jour Claude.ai (et Claude Code), `docker.yml --tags openwebui` | l'ancien jeton meurt à l'apply : le connecteur est refusé jusqu'à sa mise à jour | [Jetons MCP](#jetons-dacces-pangolin-des-connecteurs-mcp) |
| Passphrases de chiffrement des states | sur incident seulement (`encryption`) | `fallback` sur l'ancienne valeur, nouvelle valeur dans SOPS, un apply par module, retrait des replis ; celle de `pangolin_config` se tourne dans **deux** clés à la fois | une clé SOPS oubliée : lecture du state en échec côté Tofu ou côté Ansible et CI ; replis laissés : test `state_encryption_has_no_fallback` rouge | [Clés de chiffrement](#cles-de-chiffrement-sur-incident) |

Où sont les passphrases des states : `TF_VAR_state_encryption_passphrase`
(tous les modules sauf `pangolin_config`) et
`TF_VAR_pangolin_config_state_passphrase` sont dans
`secrets/secrets.sops.yaml` ; la seconde est **recopiée** (même valeur) sous le nom
`tofu_state_passphrase` dans `secrets/ansible.sops.yaml` (lue par Ansible et
par la CI, dont la clé age n'ouvre pas le fichier racine). Une seule valeur,
deux clés.

## Quelle rotation, dans quel ordre

```mermaid
flowchart TD
    A[Un secret à tourner] --> B{Nature dans<br>secrets-rotation.yaml}
    B -->|identifier| Z[Rien : pas un secret]
    B -->|database| DB[mot-de-passe-base.md<br>ALTER USER avant le déploiement]
    B -->|encryption| ENC{Fuite ou incident ?}
    ENC -->|non| Z2[Ne pas tourner]
    ENC -->|oui| ENC2[Section Clés de chiffrement<br>ou Graine des secrets d'appli]
    B -->|provider ou application| C[1. Créer la nouvelle valeur chez le tiers]
    C --> D[2. sops set, commit dans secrets/]
    D --> E{Qui la lit ?}
    E -->|Tofu| F[plan vide, puis apply si l'output change]
    E -->|Ansible| G[playbook de l'hôte --tags rôle]
    E -->|les deux| H[Tofu puis Ansible, même valeur]
    F --> I[3. Vérifier l'usage réel]
    G --> I
    H --> I
    I --> J[4. Révoquer l'ancienne valeur]
    J --> K[5. last_rotated + estimated: false<br>bump du sous-module par PR]
```

## Comment l'alerte arrive

- **Lint** (chaque PR) : `.github/scripts/check_secret_rotation.py` échoue
  si une clé d'un fichier SOPS manque à l'inventaire, si une entrée ne
  correspond plus à aucune clé, ou si une entrée est invalide (date
  absente ou future, lien vers une ancre qui n'existe pas). Ajouter un
  secret, c'est donc aussi lui ajouter une entrée ; en retirer un, retirer
  l'entrée.
- **Chaque lundi** (06:30 UTC), `.github/workflows/secrets-rotation.yaml`
  lance le même script avec `--due` : un secret dont l'échéance tombe dans
  les 30 jours, ou est dépassée, fait échouer le run et pousse « down » au
  moniteur Uptime Kuma « Rotation des secrets » (dossier Self-hosted,
  8 jours, notifié sur ntfy), avec les noms des clés. Le détail
  (échéance, procédure) est dans le résumé du run. Sans push pendant
  8 jours (workflow désactivé, URL révoquée), le moniteur passe « down »
  aussi.
- En local, depuis la racine : `python3 -I .github/scripts/check_secret_rotation.py --due`
  (sans `PUSH_URL`, rien n'est poussé).

Une entrée `estimated: true` porte la date du dernier commit qui a changé la
valeur chiffrée de la clé (les re-chiffrements complets d'un fichier, après un
changement de destinataires suivi de `sops rotate`, ne comptent pas : ils ne
touchent pas aux secrets), ou la date de son ajout si elle n'a jamais été
tournée.

## Règles communes

- **Jamais de valeur à l'écran ni dans un fichier.** Une valeur nouvelle se
  tape sans écho, ou se génère, et passe par l'entrée standard de
  `sops set` :

  ```bash
  read -rs valeur        # collée depuis la console du fournisseur
  # ou : valeur="$(openssl rand -base64 32 | tr -d '\n')"
  printf '%s' "$valeur" \
    | python3 -Ic 'import json, sys; print(json.dumps(sys.stdin.read()))' \
    | sops set --value-stdin <fichier> '["<clé>"]'
  unset valeur
  ```

  `--value-stdin` attend du JSON : `json.dumps` échappe `"` et `\`, qu'un
  `printf '"%s"'` laisserait passer (refus de sops, ou pire, un `\t` lu
  comme une tabulation et une valeur stockée fausse).

  `<fichier>` est celui de l'entrée (`file`), commande lancée depuis la
  racine de `homelab` (qui porte `.sops.yaml`). `sops set` ne re-chiffre que
  cette clé : `git -C secrets diff` ne montre qu'elle, plus `mac` et
  `lastmodified`.
- **Créer le nouveau, basculer, vérifier, révoquer l'ancien.** Un jeton
  révoqué avant que la bascule soit vérifiée coupe Tofu, la CI ou une appli.
- **Sylvain applique lui-même** (`tofu apply`, `ansible-playbook` sans
  `--check`). Merger sur `main` un changement d'`ansible/roles/**` ou d'un
  playbook déploie ; un changement du seul fichier SOPS ne déploie rien :
  le playbook se lance à la main.
- **Puis la date.** Dans `secrets/secrets-rotation.yaml`, l'entrée de chaque
  clé tournée : `last_rotated` à la date du jour, `estimated: false`, dans le
  même commit que le fichier SOPS (`chore(secrets): rotation de …`), commit
  **dans le sous-module**, poussé sur le `main` de `homelab-secrets`, puis
  le bump du sous-module dans `homelab`, par une PR :

  ```bash
  git -C secrets switch main && git -C secrets pull --ff-only   # avant sops set
  git -C secrets commit -am "chore(secrets): rotation de …" && git -C secrets push
  git add secrets && git commit -m "chore(secrets): rotation de …"   # branche de PR
  ```

  La CI (Lint, déploiement, échéances) lit le commit qu'épingle `homelab` :
  avant le merge du bump, le moniteur reste « down » et le déploiement lit
  l'ancienne valeur. Le lundi suivant le merge, il repasse « up » si plus
  rien n'est dû.

## Jetons de fournisseurs (chaque année)

### Hetzner

- `HCLOUD_TOKEN` (fichier racine, lu par le provider hcloud de
  `tofu/pangolin` et par `ansible/inventory/hetzner.py`) : Console Hetzner,
  projet du homelab, Security → API tokens, nouveau jeton **Read & Write**.
  `sops set`, puis `mise run plan-pangolin` : le plan doit être vide, et
  `ansible-inventory --graph` (depuis `ansible/`) doit toujours lister
  pangolin et flip. Supprimer l'ancien jeton dans la Console.
- `hcloud_readonly_token` (fichier Ansible, secret
  `STORAGE_BOX_QUOTA_HCLOUD_TOKEN` de l'environnement `storage-box-quota`) :
  même écran, permission **Read** seulement, puis `sops set` et
  `tofu -chdir=tofu/github apply` (voir [tofu/github/README.md](../../tofu/github/README.md)).
  Vérifier par un lancement manuel du workflow *Storage Box quota*, puis
  supprimer l'ancien jeton. Le même jeton nourrit le rapport des coûts
  (rôle `cost_report`) : `ansible-playbook docker.yml --tags cost_report`,
  puis `sudo systemctl start cost-report` sur la VM docker, et Hetzner ne
  doit pas être « en erreur » dans `journalctl -u cost-report`.

### OVH

Trois applications d'API distinctes, chacune un triplet
application key / application secret / consumer key :

| Clés (fichier) | Sert à | Après la bascule |
|---|---|---|
| `OVH_APPLICATION_KEY`, `OVH_APPLICATION_SECRET`, `OVH_CONSUMER_KEY` (racine) | provider ovh de `tofu/dns`, `tofu/s3_state`, `tofu/keepass_backup`, `tofu/guestroll_storage`, `tofu/media_cold_storage`, `tofu/pangolin` (déclaré, sans ressource), `tofu/ref`, `tofu/site`, `tofu/1y`, `tofu/planning`, `tofu/ardoise`, `tofu/docs`, `tofu/kdvc` | un `plan` vide dans chacun de ces modules |
| `nas_ovh_application_key`, `nas_ovh_application_secret`, `nas_ovh_consumer_key` (Ansible) | défi DNS-01 de Let's Encrypt du Traefik du NAS (`nas_proxy`) | `ansible-playbook nas.yml --tags nas_proxy`, puis un renouvellement de certificat réussi dans les logs de `nas-proxy` |
| `pangolin_ovh_application_key`, `pangolin_ovh_application_secret`, `pangolin_ovh_consumer_key` (Ansible) | défi DNS-01 des jokers `*.sylvain.cloud` et `*.sylvain.dev` du Traefik de Pangolin (ADR 0031) | `ansible-playbook pangolin.yaml --tags pangolin` (redémarre la pile), puis un renouvellement réussi : `docker logs traefik 2>&1 \| grep -i acme` |
| `papra_ovh_application_key`, `papra_ovh_application_secret`, `papra_ovh_consumer_key` (Ansible) | lecture des factures OVH (`GET /me/bill` et `GET /me/bill/*` seulement), dépôt des PDF dans Papra (`papra-ovh.timer`) | `ansible-playbook docker.yml --tags papra`, puis `sudo systemctl start papra-ovh.service && journalctl -u papra-ovh -n 20` (« Passage terminé », moniteur « Papra : factures OVH » UP) |

L'application de Pangolin est restreinte à `POST record`, `POST refresh` et
`DELETE record/*` des deux zones (lien `createToken` prérempli dans
`ansible/roles/pangolin/defaults/main.yml`). Elle ne sert qu'à l'émission et au
renouvellement : une clé cassée ne se voit qu'au renouvellement suivant.

Rotation :

1. Créer une nouvelle application avec les **mêmes droits** que l'ancienne
   (les relire avant : console OVH, ou `GET /me/api/credential` dans la
   console d'API). L'API OVH ne crée pas d'application
   (`/me/api/application` ne fait que `GET` et `DELETE`) : clé et secret
   d'application restent à la main, sur `https://eu.api.ovh.com/createApp/`.
2. Pour Tofu, passer clé et secret d'application par `sops set`, puis
   renouveler la consumer key par `ovh_credentials.py` (ci-dessous), qui la
   range par `sops set` sans passer par le terminal. Pour le NAS et Pangolin,
   refaire la consumer key à la main par le lien `createToken` de `nas_proxy`
   ou `pangolin` (`defaults/main.yml`), puis `sops set`.
3. Vérifier la bascule (colonne « Après la bascule »). Pour Tofu, après les
   étapes 3 à 5 du pas à pas (validation de l'URL, plans vides, écriture
   éprouvée).
4. Supprimer l'ancienne application dans la console OVH : cela révoque tous
   ses identifiants.

##### Ne jamais révoquer

Les applications des jokers TLS (`pangolin_ovh_*`, `nas_ovh_*`) et celle du
plugin ACME de Proxmox : leur suppression coupe l'émission des certificats.
Leur ancien identifiant ne se révoque qu'une fois leur remplaçant validé par un
renouvellement réussi, jamais pendant la rotation de Tofu. L'ancienne
application de Tofu, elle, se supprime une fois la nouvelle validée.

#### Applications du compte OVH hors rotation de Tofu

- `pangolin_ovh_*` : DNS-01 des jokers sur Pangolin (jeton du 09/11/2026).
- `nas_ovh_*` : DNS-01 du Traefik du NAS (jeton du 10/11/2026, PR #1355).
- `papra_ovh_*` : lecture seule des factures (`GET /me/bill`, `GET /me/bill/*`), rôle `papra`. Son application ne sert qu'à cela : la consumer key se refait par `https://eu.api.ovh.com/createToken/?GET=/me/bill&GET=/me/bill/*` (application créée sur `createApp`, nommée « papra-factures »), sans toucher à Tofu ni aux certificats ; un jeton cassé se voit au passage suivant (moniteur DOWN), sans autre conséquence que des factures non déposées.
- Le plugin ACME de Proxmox (certificat de `pve.sylvain.cloud`, « ACME DNS-01
  OVH, configuré sur le nœud », `tofu/proxmox/provider.tf`), hors SOPS. Le
  suivi du mainteneur cite une application `proxmox-acme`, et aussi l'usage de
  `nas_ovh_*` par ce plugin. Le dépôt ne dit pas quel jeton il utilise : **à
  vérifier sur le nœud avant toute révocation.**
  1. Datacenter → ACME → Challenge Plugins, ouvrir le plugin OVH et relever
     `OVH_AK`, l'application key (ce n'est pas le secret ; ne rien copier hors
     du poste).
  2. Dans la console OVH (identifiants d'API), la comparer aux applications
     que `list` marque hors rotation.
  3. **Si c'est l'application de Tofu** (`OVH_APPLICATION_KEY`), le garde-fou
     « usage récent » ne protège pas Proxmox : l'ACME n'appelle l'API qu'au
     renouvellement, environ tous les 60 jours, donc son dernier usage précède
     la création du nouvel identifiant et `revoke` accepterait de le révoquer ;
     le certificat de l'hôte casserait au renouvellement suivant. Ne révoquer
     **aucun** ancien identifiant tant que celui de Proxmox n'est pas
     identifié et que Proxmox n'est pas passé sur un identifiant dédié
     (application séparée, droits DNS-01 seulement).
  4. **Renouvellement en échec depuis le 23/12/2026** (« Consumer key is ok »
     puis « invalid domain », certificat valable jusqu'au 21/01/2027) : la clé
     existe mais, sans doute, ne voit plus aucune zone (droits non relus). Le
     plugin (acme.sh) cherche la zone par `GET /domain/zone/<zone>` ; une clé
     limitée à `record` ne suffit donc pas. Les droits d'une consumer key ne se
     modifient pas : créer une application dédiée (« proxmox-acme ») et sa clé,
     validité illimitée, par
     `https://eu.api.ovh.com/createToken/?GET=/auth/time&GET=/domain&GET=/domain/zone/*&POST=/domain/zone/sylvain.cloud/record&DELETE=/domain/zone/sylvain.cloud/record/*&POST=/domain/zone/sylvain.cloud/refresh`,
     puis reporter `OVH_AK`, `OVH_AS` et `OVH_CK` dans le plugin (Datacenter →
     ACME → Challenge Plugins). Relancer par Nœud → Système → Certificats →
     commander ; le journal est dans la tâche `acmenewcert` (`acmerenew` pour le
     renouvellement automatique).
- Le rapport des coûts (rôle `cost_report`) n'utilise plus OVH (clés
  `costs_ovh_*` retirées) : rien à y chercher.

#### Consumer key de Tofu : `ovh_credentials.py`

`.github/scripts/ovh_credentials.py` lit `OVH_APPLICATION_KEY`,
`OVH_APPLICATION_SECRET`, `OVH_CONSUMER_KEY`, `OVH_CLOUD_PROJECT_ID` et
`home_ip` dans l'environnement que mise charge depuis le fichier racine. Il
n'affiche, n'écrit sur disque ni ne passe en argument aucun secret : la
nouvelle consumer key va de la réponse de l'API à l'entrée standard de
`sops set --value-stdin`. Toute réponse de forme inattendue fait échouer la
commande sans rien révoquer.

Sous-commandes : `list`, `renew`, `revoke <id>`. `--allowed-ip` (répétable)
vaut pour les trois.

##### Pas à pas

Depuis la racine de `homelab`, sous-module `secrets/` sur `main` à jour et
sans modification (`git -C secrets status`) :

1. Lister les identifiants :

   ```bash
   mise exec -- python3 -I .github/scripts/ovh_credentials.py list
   ```

   Valider l'identifiant temporaire. La liste donne l'application, l'état, les
   dates, les IP et les règles de chaque identifiant. `*` marque celui en
   cours : noter son id. Seuls les identifiants `[rotation]` sont concernés.
   Sans `*`, voir « Première rotation ».
2. Renouveler :

   ```bash
   mise exec -- python3 -I .github/scripts/ovh_credentials.py renew
   ```

   L'outil demande l'identifiant, range la consumer key dans
   `secrets/secrets.sops.yaml` (`OVH_CONSUMER_KEY`, non commitée), puis affiche
   l'URL de validation. Si `sops` échoue, l'URL n'est pas affichée :
   l'identifiant reste en attente puis expire seul ; relancer `renew`.
3. Ouvrir l'URL, se connecter au compte OVH, choisir la durée de validité
   proposée et valider. Aucune API ne fait cette étape ; tant qu'elle n'est pas
   faite, Tofu échoue avec la clé rangée.
4. Vérifier qu'un plan est vide dans chaque module (échec : « Retour arrière »
   plus bas) :
   - `mise run plan-pangolin` (`tofu/pangolin` déclare le provider) ;
   - `mise run plan-ref`, `mise run plan-planning` et `mise run plan-ardoise`, `GITHUB_TOKEN` exporté
     avant (`export GITHUB_TOKEN="$(gh auth token)"`) ;
   - `mise exec -- tofu -chdir=tofu/<module> plan` pour `dns`, `s3_state`,
     `keepass_backup`, `guestroll_storage`, `media_cold_storage`, `site`, `1y`, `docs` et `kdvc`.
5. Prouver les écritures avant de toucher à l'ancien identifiant : un plan ne
   teste que les lectures, pas `PUT`, `DELETE` ni le rafraîchissement de zone.
   Faire un `apply` anodin et réversible dans `tofu/dns` : le `ttl` de
   `ovh_domain_zone_record.memoire_epsi` (`redirect.tf`) de 300 à 301, apply,
   puis remis à 300, apply, sans commit. Cela prouve `PUT record/*` et
   `POST refresh` ; `DELETE` et les écritures du projet cloud ne sont prouvés
   qu'au prochain changement réel.
6. Relancer `list` : le nouvel identifiant doit porter `*` et être `validated`.
7. Révoquer l'ancien :

   ```bash
   mise exec -- python3 -I .github/scripts/ovh_credentials.py revoke <ancien id>
   ```

   Valider l'identifiant temporaire (avec `DELETE`), puis taper l'id pour
   confirmer (`--yes` saute cette confirmation). Si l'application de Proxmox
   est celle de Tofu, ne rien révoquer (voir plus haut).
8. Mettre la date de `OVH_CONSUMER_KEY` dans `secrets-rotation.yaml`, puis
   faire le commit et le bump comme dans « Règles communes ».

**Retour arrière** si un plan ou l'apply échoue (droit manquant, IP) :

1. Toujours avec la nouvelle clé dans le fichier, lancer `list` : le nouvel
   identifiant porte `*`, noter son id.
2. Lancer `revoke <nouvel id> --force-current`, avant de toucher au fichier.
   C'est la nouvelle clé qui lit l'identifiant en cours, et elle en a la règle,
   ce que l'ancienne n'a peut-être pas. Si elle est refusée (IP fausse),
   `list` n'a pas de `*` et `revoke` s'arrête : le nouvel identifiant est le
   `[rotation]` créé à l'heure du `renew` ; le supprimer dans la console OVH.
3. `git -C secrets restore secrets.sops.yaml` : rien n'est commité, le fichier
   revient à l'ancienne clé, toujours valide chez OVH. Vérifier qu'un plan
   repasse.
4. Corriger `access_rules()` par PR avant de recommencer.

##### Garde-fous de l'outil

- `list` affiche tous les identifiants du compte, chacun avec le nom et la
  description de son application. Ceux des autres applications sont marqués
  `[AUTRE APPLICATION, hors rotation]`.
- `revoke` refuse tout identifiant qui n'appartient pas à l'application de
  `OVH_APPLICATION_KEY` (les deux `applicationId` doivent être des entiers ;
  aucune option ne lève ce refus).
- `revoke` refuse l'identifiant en cours, sans `--force-current`.
- `revoke` refuse un identifiant dont la dernière utilisation est postérieure
  à la création de l'identifiant en cours (un autre système s'en sert encore),
  sans `--ignore-recent-use`.
- `revoke` ne révoque qu'un identifiant à la fois.

##### Identifiant temporaire

Le jeton de Tofu n'a aucune route `/me/api/…` : il ne peut ni lister ni
révoquer d'identifiant, donc ni ceux du NAS, de Pangolin ou de Proxmox. `list`
et `revoke` demandent donc un **identifiant temporaire** (`POST
/auth/credential`, non signé : la clé d'application suffit), restreint à
`home_ip` comme le jeton. Ses règles :

- pour `list` : `GET /auth/currentCredential`, `GET /me/api/credential`,
  `GET /me/api/credential/*` et `POST /auth/logout` ;
- pour `revoke <id>` : `GET /auth/currentCredential`, `GET` et `DELETE` du seul
  `/me/api/credential/<id>`, et `POST /auth/logout`. Les garde-fous ne lisent
  que l'identifiant visé et l'identifiant en cours.

L'outil affiche l'URL de validation : la valider avec la durée la plus courte
proposée, puis appuyer sur Entrée. Il lit alors l'id du temporaire. La clé
reste en mémoire le temps de la commande, n'est écrite ni dans SOPS ni sur
disque, et l'outil l'expire par `POST /auth/logout` à la fin, même après une
erreur ou un Ctrl-C.

Si ce logout échoue, l'outil affiche l'id du temporaire et la commande qui le
supprime : `revoke <id> --ignore-recent-use` (l'option est nécessaire parce
qu'il vient de servir). Dans une exécution suivante, `list` montre cet orphelin
**sans marque**, comme un identifiant ordinaire : `t` ne désigne que le
temporaire de la commande en cours. Si l'outil est tué avant d'avoir lu l'id :

- un identifiant jamais validé expire seul ;
- un identifiant validé vit jusqu'à la fin de la durée choisie. Le repérer dans
  `list` (création à l'heure de la commande, règles `/me/api` seulement), puis
  le supprimer par `revoke <id> --ignore-recent-use`.

##### Règles du jeton de Tofu

Elles sont dans `access_rules()` du script, relues en PR. Ce sont les routes
que le provider `ovh` 2.26.0 appelle pour les ressources des modules, lues dans
son source :

- `GET /auth/details`, appelée au démarrage du provider (`ovh/config.go`,
  `authenticate()`) : si elle est refusée, chaque `plan` échoue.
  `GET /auth/time` est sans authentification et ne demande pas de règle.
- `GET /auth/currentCredential` : le jeton lit son propre identifiant, et le
  script sait ainsi lequel est en cours. Il ne lit rien d'autre.
- Pour chacune des quatre zones (`sylvain.cloud`, `sylvain.dev`,
  `sylvainmetayer.fr`, `metayer.dev`) :
  - `/domain/zone/<zone>/record` en `GET` et `POST`, `record/*` en `GET`,
    `PUT` et `DELETE` ;
  - `POST /domain/zone/<zone>/refresh` ;
  - `/domain/zone/<zone>/redirection` et `redirection/*`, mêmes méthodes.
- Pour le projet Public Cloud :
  - `GET /cloud/project/<projet>/role` ;
  - `/cloud/project/<projet>/user` en `GET` et `POST`, `user/*` en `GET`,
    `POST`, `PUT` et `DELETE` (utilisateurs S3, leurs clés, leurs politiques) ;
  - `/cloud/project/<projet>/region/*` en `GET`, `POST`, `PUT` et `DELETE`
    (buckets) : un joker par région, le projet n'a pas de route plus étroite
    pour les buckets ;
  - `GET` et `PUT /publicCloud/project/<projet>/storage/object/bucket/<REGION>_<nom>/lifecycle`
    pour chaque bucket de `LIFECYCLE_BUCKETS` (cycle de vie, API v2,
    `ovh_cloud_storage_object_bucket_lifecycle`). Une règle ne porte pas la
    version de l'API : écrite `/v2/…`, elle n'accorde rien (403 le
    02/12/2026) ; un test l'interdit.

Le jeton n'a aucun droit sur le reste du projet (instances, réseau,
facturation). Le test échoue si un module touche une autre zone, prend une
autre ressource ou data source `ovh`, ou change de version de provider : dans ce
cas, relire les routes dans le source du provider avant de monter la version.

##### Restriction par IP

Le jeton est limité à l'IP de la maison (`allowedIPs`, `home_ip` en `/32`, ou
`/128` en IPv6). Tofu ne tourne jamais en CI avec cette clé : un `plan` lancé
ailleurs est refusé, il n'y a rien à passer au plan.

- Travailler depuis un autre réseau : refaire un jeton par
  `renew --allowed-ip <bloc>` (option répétable), puis valider, vérifier et
  révoquer comme au pas à pas.
- L'IP de la maison change (box remplacée, opérateur, maison perdue) : Tofu est
  coupé. `renew` marche alors de n'importe où, puisqu'il ne demande que la clé
  d'application : mettre `home_ip` à jour, ou passer `--allowed-ip`, puis suivre
  le pas à pas.

[bbox-remplacee.md](bbox-remplacee.md) et
[perte-totale-maison.md](perte-totale-maison.md) renvoient ici.

##### Première rotation

Le jeton actuel a été créé à la main avant cet outil. Rien n'établit qu'il a la
règle `GET /auth/currentCredential`. S'il ne l'a pas, `list` affiche
« Identifiant en cours NON MARQUÉ » et aucun `*`. La portée `[rotation]` reste
juste, puisqu'elle vient de l'application du temporaire. Reconnaître l'ancien
identifiant parmi les `[rotation]` :

- ses règles portent sur les zones DNS et le projet cloud, sans `/me/api` ;
- ses IP autorisées (probablement « toutes ») ;
- sa création est la plus ancienne ;
- son dernier usage correspond au dernier `plan` (en lancer un juste avant
  `list` pour le rendre évident).

Noter son id. Ce cas ne change que l'étape 1. Le retour arrière (étape 2) et
la révocation (étape 7) s'appuient sur la **nouvelle** clé, qui a la règle :
`revoke` lancé avec l'ancienne clé s'arrête avant toute demande (« garde-fous
impossibles »).

À contrôler à la première rotation, faute d'avoir pu le vérifier sans l'API
réelle :

- les durées proposées sur la page de validation (la plus courte pour le
  temporaire) ;
- qu'un identifiant jamais validé expire bien seul ;
- que `POST /auth/logout` expire bien le temporaire : il doit disparaître du
  `list` suivant ;
- qu'une règle sans chaîne de requête couvre une requête qui en porte une : le
  provider appelle par exemple `…/region/<r>/storage/<b>?…` et
  `…/object?withVersions=true` sous la règle `…/region/*` ;
- qu'un `*` couvre plusieurs segments de chemin (`/me/api/credential/*` pour
  `…/<id>/application`, `…/region/*` pour les buckets) ;
- que `/publicCloud/…/bucket/<REGION>_<nom>/lifecycle` (sans `/v2`) couvre `GET`
  et `PUT` du cycle de vie (la destruction de la ressource passe aussi par
  `PUT`, lu dans le source 2.26.0) : un 403 au `plan` de `tofu/keepass_backup`
  se lit ici.

### Clés S3 des states

- `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` (fichier racine, utilisateur
  OVH `tf_state`, lecture-écriture de tous les states) : comme le
  23/10/2026 (`tofu/s3_state/user.tf`), une **nouvelle ressource**
  `ovh_cloud_project_user_s3_credential` (`tf_state_<année>`) à côté de
  l'ancienne et les outputs `s3_access_key`/`s3_secret_key` qui pointent
  dessus, `tofu apply` dans `tofu/s3_state`, `sops set` des deux clés depuis
  `tofu -chdir=tofu/s3_state output -raw …` (jamais affiché : directement
  dans le `printf` de `sops set`), un `plan` vide dans chaque module à
  backend S3, puis la suppression de l'ancienne ressource dans un second
  apply (le backend de `tofu/s3_state` écrit son state avec ces clés-là).
- **Purger les anciennes versions en clair du state de `pangolin_config`.**
  Le bucket est versionné (`tofu/s3_state/storage.tf`) et ce state n'est
  chiffré que depuis le 12/11/2026 (`docs/conventions/opentofu.md`) : ses
  versions d'avant restent lisibles avec n'importe quelle clé S3 du bucket,
  donc un accès au bucket redonne les anciens secrets. Elles contiennent tout
  le fichier racine `secrets/secrets.sops.yaml`, que l'ancien
  `data "sops_file"` y écrivait (commentaire de `mise.toml`, audit sc1) :
  **tout ce fichier est à tourner**, pas seulement les clés S3. **Non testé.**
  Aucune clé actuelle ne liste les versions de ce bucket : la politique de
  `tf_state` (`tofu/s3_state/user.tf`) n'a pas `s3:ListBucketVersions`, et la
  clé admin de `tofu/keepass_backup` est limitée à son propre bucket. Passer
  par la console OVH (bucket, versions de l'objet), ou ajouter
  `s3:ListBucketVersions` à `tf_state` le temps de la purge (PR, apply, retrait
  après). Le geste, sous `mise exec --` avec `--endpoint-url
  https://s3.eu-west-par.io.cloud.ovh.net` sur chaque commande :
  1. `aws s3api list-object-versions --bucket homelab-tf-state-sylvain
     --prefix homelab/pangolin_config.tfstate` ; le préfixe ramène aussi
     `homelab/pangolin_config.tfstate.tflock` : ne garder que les entrées dont
     `Key` vaut exactement `homelab/pangolin_config.tfstate`.
  2. Trier par chiffrement, pas par date (la migration du 12/11 a laissé des
     versions en clair le même jour) : `aws s3api get-object --bucket … --key
     homelab/pangolin_config.tfstate --version-id <id> /dev/stdout | jq
     'has("encrypted_data")'` (OVH lit une version par `GetObject`). Vérifier
     d'abord `true` pour la version `IsLatest` ; si elle répond `false`, tout
     arrêter.
  3. Pour chaque version `false` et elle seule : `aws s3api delete-object
     --bucket homelab-tf-state-sylvain --key homelab/pangolin_config.tfstate
     --version-id <id>`. Jamais sans `--version-id` (cela poserait un marqueur
     de suppression sur le state courant), jamais une autre `Key`.
  4. Relancer l'étape 1 puis 2 : seules des versions `true` restent, et un
     `plan` de `tofu/pangolin_config` passe.
- `state_s3_access_key`, `state_s3_secret_key` (fichier Ansible, utilisateur
  `ansible_state_reader`, lecture du seul state de `pangolin_config`) : même
  méthode sur `tofu/s3_state/user_ansible.tf`, puis un playbook en
  `--check --tags setup` qui lit les sorties de `pangolin_config` (`tofu output`, `ansible/tasks/pangolin_config_outputs.yml` : module initialisé requis,
  voir la note de la « Clé API Pangolin »).

### Proxmox

`PROXMOX_TOKEN` (fichier racine, `tofu/proxmox`) : interface Proxmox,
Datacenter → Permissions → API Tokens, nouveau jeton pour le même
utilisateur, **même case « Privilege Separation »** et mêmes permissions
que l'ancien. `sops set` (format `utilisateur@realm!id=secret`),
`mise run plan-proxmox` vide, puis supprimer l'ancien jeton.

### Cloudflare

`CLOUDFLARE_API_TOKEN` (fichier racine, `tofu/ref`, `tofu/site`, `tofu/1y`,
`tofu/planning`, `tofu/ardoise`, `tofu/docs`, `tofu/kdvc`) : tableau de bord Cloudflare, My Profile → API Tokens,
**Roll** du jeton existant (mêmes permissions, nouvelle valeur), `sops set`,
puis un `plan` vide dans les sept modules (avec `GITHUB_TOKEN` exporté, voir leurs
README).

`SITE_CF_ANALYTICS_TOKEN` (fichier racine, `tofu/site` : secret Pages
`CF_ANALYTICS_TOKEN` de production, lu par la page « les plus lus ») : même
écran, **Roll** du jeton (mêmes permissions), `sops set`, puis
`apply` de `tofu/site` et un nouveau déploiement Pages pour qu'il soit pris.

### Bot Telegram

`uptimekuma_telegram_bot_token` (fichier racine, notification « Telegram »
d'Uptime Kuma, `tofu/pangolin_config/notifications.tf`) : dans Telegram,
@BotFather → `/mybots` → le bot → **API Token** → **Revoke current token**,
`sops set`, puis `apply` de `tofu/pangolin_config`. Si Beszel utilise le même
bot (`beszel_telegram_bot_token`), le mettre à jour aussi, puis
`docker.yml --tags beszel_alerts`. Le chat id ne change pas.

### Clé API Pangolin

`pangolin_api_key` (fichier racine, provider de `tofu/pangolin_config`) :
interface de Pangolin, organisation, API Keys, nouvelle clé avec les mêmes
permissions. `sops set`, `plan` de `tofu/pangolin_config` vide, puis
supprimer l'ancienne clé dans l'interface. Avant ce plan, et avant tout
`plan` de ce module : `mise run provider-fork`, puis
`mise exec -- tofu -chdir=tofu/pangolin_config init` (le module n'est pas
initialisé par défaut).

`pangolin_root_api_key` (même fichier, alias `pangolin.root`, servi au seul
fournisseur d'identité de `pocket_id.tf`) : même chemin dans l'**admin du
serveur**, API Keys, avec les seules actions des fournisseurs d'identité et
de leurs politiques d'organisation, plus « voir une organisation » (la sonde
de démarrage du provider la lit, 403 sinon) ; une clé d'organisation ne peut
pas créer d'IdP.

### Clé API Anthropic (passerelle IA)

`pangolin_ai_anthropic_api_key` (fichier racine, lue par
`tofu/pangolin_config/ai_gateway.tf`) : console Anthropic, workspace de la
passerelle, nouvelle clé. `sops set`, monter le sous-module, `plan` de
`tofu/pangolin_config` (seul `pangolin_ai_provider.anthropic` change), `apply`,
un appel avec une clé virtuelle, puis révoquer l'ancienne clé. Les clés
virtuelles des applis ne changent pas.

### Clé API OpenRouter (passerelle IA)

`pangolin_ai_openrouter_api_key` (fichier racine, lue par
`tofu/pangolin_config/ai_gateway.tf`) : openrouter.ai, Settings, Keys, nouvelle
clé avec une limite de crédit. `sops set`, monter le sous-module, `plan` de
`tofu/pangolin_config` (seul `pangolin_ai_provider.openrouter` change), `apply`,
un appel avec la clé virtuelle `openrouter`, puis supprimer l'ancienne clé.

### Jeton API Infomaniak (passerelle IA)

`pangolin_ai_infomaniak_api_key` (fichier racine, lue par
`tofu/pangolin_config/ai_gateway.tf`) : manager Infomaniak, Développeur, Jetons
API, nouveau jeton de portée AI Tools. `sops set`, monter le sous-module,
`plan` de `tofu/pangolin_config` (seul `pangolin_ai_provider.infomaniak`
change), `apply`, un appel à un modèle d'Infomaniak, puis révoquer l'ancien
jeton. `pangolin_ai_infomaniak_product_id` est un identifiant, sans rotation.

## Secrets d'application (tous les deux ans)

### Secret d'appli lu par Ansible

Clé ou jeton qu'un rôle écrit dans le compose ou le `.env` d'une appli
(clés MCP, secrets OIDC, `promptoramix_linkx_secret`,
`pangolin_maxmind_license_key`, `beszel_agent_tokens`,
`dawarich_chibigeo_api_key`, `immich_timelapse_api_key`…) :

1. Créer la nouvelle valeur là où elle est émise : `openssl rand` pour un
   secret partagé que le homelab invente ; le service tiers sinon (MaxMind :
   compte, License keys ; Keycloak : `openssl rand`, puis
   `tofu/keycloak_planning`, qui lit le secret OIDC dans SOPS ; Linkx : le secret partagé se change des deux
   côtés en même temps).
2. `sops set`, puis le playbook de l'hôte limité au rôle :
   `ansible-playbook <playbook> --tags <rôle>` (`--check --diff` d'abord,
   sans `-v` : le diff d'un fichier `0600` est masqué).
3. Vérifier l'appli (moniteur Uptime Kuma, un appel du client de la clé),
   puis révoquer l'ancienne valeur chez le tiers.

`beszel_agent_tokens` est un dictionnaire par hôte : le hub
(`docker.yml --tags beszel`) puis l'agent de chaque hôte changé
(`--tags beszel_agent` de son playbook).

`homepage_beszel_password` (superuser PocketBase du widget Beszel de
Homepage) : `openssl rand -base64 32`, `sops set`, puis
`docker.yml --tags beszel,homepage`. Le rôle beszel voit que l'ancien mot de
passe ne se connecte plus et le remplace (`beszel superuser upsert`), le rôle
homepage réécrit sa configuration. Rien à changer dans l'interface.

`jellystat_jellyfin_api_key` : clé d'API de Jellyfin (Tableau de bord → Avancé → Clés API, nom `jellystat` ; une clé Jellyfin n'a pas de périmètre, elle
vaut un administrateur), lue par Jellystat pour lire la médiathèque et les
lectures. Le rôle `jellystat` ne déploie rien tant qu'elle manque, et l'appli est en
pause depuis le 26/12/2026 (vérification à sa reprise). Rotation :
`sops set`, puis `ansible-playbook docker.yml --tags jellystat` (redémarre
Jellystat), vérifier qu'une synchronisation passe (Jellystat, Paramètres →
Tâches), puis supprimer l'ancienne clé dans Jellyfin.

`victoria_logs_agent_passwords` (un mot de passe par hôte) aussi : vmauth
(`docker.yml --tags victoria_logs`), puis l'agent de journaux de chaque hôte
changé, faute de quoi ses envois sont refusés (401) jusqu'à son passage.
`victoria_logs_ui_password` sert à l'interface et au contrôle de la clé de CI :
`docker.yml --tags victoria_logs,ci_key_audit`, sinon ce contrôle reçoit des 401
et son moniteur tombe.

### Clé API statique de Pocket ID

`pocket_id_static_api_key`, **la même valeur** dans `ansible.sops.yaml` (le
rôle `pocket_id` la pose en `STATIC_API_KEY`) et dans `secrets.sops.yaml` (le
provider `pocketid` de `tofu/pangolin_config` s'en sert) : droits
d'administration sur Pocket ID. Rotation, dans cet ordre (l'ancienne cesse de
marcher au redémarrage) :

1. `K=$(openssl rand -hex 32)`, puis `sops set` de la clé dans les deux
   fichiers avec `"$K"`, sans l'afficher ; commit dans `homelab-secrets`,
   bump du sous-module.
2. `ansible-playbook pangolin.yaml --tags pocket_id` (redémarre Pocket ID,
   quelques secondes sans login).
3. `tofu plan` de `pangolin_config` : vide, ce qui prouve que la nouvelle clé
   lit l'API.

### Jetons d'accès Pangolin des connecteurs MCP

TREK (`claude-ai`, `claude-code`), Monica 6 (`claude-ai`, `claude-code`,
`openwebui`) et HealthLog (`claude-ai`, `openwebui`) ont chacun un jeton
d'accès Pangolin par client, des ressources Tofu
(`pangolin_resource_access_token.<appli>_mcp_clients`, dans
`tofu/pangolin_config/website_trek.tf`, `website_monica_crm.tf`,
`website_healthlog.tf`), pas des clés SOPS : ni échéance, ni entrée dans
`secrets-rotation.yaml`. Rotation sur fuite de l'URL du connecteur ou d'un
en-tête (l'URL porte le jeton, `?p_token=<id>.<jeton>`) :

1. Dans `tofu/pangolin_config` (initialisé : `mise run provider-fork`, puis
   `init`), lire le plan avant d'appliquer (un seul jeton remplacé, rien
   d'autre) puis, par exemple pour Monica :
   `mise exec -- tofu -chdir=tofu/pangolin_config apply -replace='pangolin_resource_access_token.monica_crm_mcp_clients["claude-ai"]'`.
   Le jeton est détruit puis recréé : l'ancien cesse de marcher à l'apply, et
   le connecteur est refusé par Pangolin jusqu'à l'étape 3.
2. Relire la sortie (`mise exec -- tofu -chdir=tofu/pangolin_config output -json monica_crm_mcp_client_access_tokens`,
   ou `healthlog_…`, `trek_…`) : `connector_url` du client remplacé.
3. Client par client : Claude.ai, retirer le connecteur et le recréer avec la
   nouvelle `connector_url` (la page d'accord de l'appli peut revenir : non
   éprouvé) ; Claude Code, les deux en-têtes `headers` de la sortie ;
   Open WebUI (jeton `openwebui` de Monica ou de HealthLog) :
   `ansible-playbook docker.yml --tags openwebui`, qui relit la sortie Tofu et
   réécrit l'URL dans `compose.yaml` (README du rôle `openwebui`). Le client
   OAuth enregistré dans SOPS (`openwebui_*_oauth_client_info`) n'est pas
   touché.
4. Vérifier un appel de chaque client. Rien à écrire dans SOPS ni dans
   `secrets-rotation.yaml`.

### Widgets de Homepage

Clés `homepage_*` de `secrets/ansible.sops.yaml`, lues par le rôle
`homepage` (`defaults/main.yml`, `homepage_link_widgets_extra`). Chacune est
facultative : absente ou vide, son widget n'est pas rendu, le reste de la
page si. Création et rotation suivent le même chemin :

1. Créer la valeur dans l'application (privilège minimal ci-dessous).
2. `sops set` par la commande des règles communes
   (`<fichier>` = `secrets/ansible.sops.yaml`).
3. `ansible-playbook docker.yml --tags homepage`, puis vérifier la carte.
4. Révoquer l'ancienne valeur dans l'application.

Une clé ajoutée au fichier SOPS reçoit son entrée dans
`secrets/secrets-rotation.yaml` dans le même commit (`how` : ce paragraphe).
Entre parenthèses, le `kind` de l'entrée.

- `homepage_proxmox_token_id` (`identifier`, inchangé par une rotation),
  `homepage_proxmox_token_secret` (`provider`) : widget Proxmox (lien Proxmox)
  et CPU/mémoire de la VM 100 et du LXC 200 (cartes d'hôte). Utilisateur
  `homepage@pve`, jeton à séparation de privilèges, rôle `PVEAuditor` sur `/` :
  voir ci-dessous.
- `homepage_pangolin_api_key` (`provider`) : Pangolin, sites et ressources.
  Interface de Pangolin, organisation, API Keys : clé d'organisation avec
  **List Sites** et **List Resources** seulement.
- `homepage_speedtest_tracker_token` (`application`) : dernier test de Speedtest
  Tracker. Interface de Speedtest Tracker, API Tokens : capacité
  **results:read** seule.
- `homepage_immich_api_key` (`application`) : utilisateurs, photos, vidéos,
  stockage d'Immich. Compte **admin** (l'API `/api/server/statistics` l'exige),
  Account Settings → API Keys : permission **server.statistics** seule.
- `homepage_jellyfin_api_key` (`application`) : médiathèque et lectures en
  cours. Jellyfin, Tableau de bord → Avancé → Clés API (clé d'administration :
  risque accepté, `docs/supervision.md`).
- `homepage_karakeep_api_key` (`application`) : favoris, listes, étiquettes.
  Sert aussi aux trois liens du dimanche (`karakeep-reread.timer`) : après
  rotation, déployer aussi `docker.yml --tags karakeep`.
  Karakeep, compte dont on veut les compteurs, User Settings → API Keys (tous
  ses droits : risque accepté).
- `homepage_calendar_ics_url`, `homepage_calendar_top_nous_ics_url`
  (`application`) : agendas iCal Perso et Top nous. Nextcloud, Agenda →
  l'agenda → Partager → lien public en lecture seule, puis « Copier le lien
  d'abonnement » : `webcal://…/remote.php/dav/public-calendars/<jeton>?export`, à
  enregistrer en `https://`.
- `homepage_uptimekuma_api_key` (`application`) : Supervision, Sondes en panne,
  Sauvegardes, Maintenance (lues par `kuma-summary` dans `/metrics`). Uptime
  Kuma, Paramètres → Clés d'API → Ajouter : nom `homepage`, sans expiration ; la
  clé (`uk<id>_…`) n'est affichée qu'une fois. Une clé d'Uptime Kuma n'ouvre que
  `/metrics`, en lecture ; tant qu'il en existe une active, `/metrics` refuse le
  compte administrateur. Rotation : nouvelle clé, `sops set`, déploiement, puis
  désactiver et supprimer l'ancienne.
- `homepage_grocy_api_key` (`application`) : Grocy, à consommer, dates passées,
  manquants, tâches en retard (lus par `apps-summary`). Grocy, en admin : Gérer
  les utilisateurs → Ajouter `homepage` (mot de passe `openssl rand -base64 32`,
  jamais utilisé), **toutes les permissions décochées** (la lecture de l'API
  n'en demande aucune) ; se connecter avec ce compte, menu ⚙ → Gérer les clés
  d'API → Ajouter, type `default`. La clé lit toute la base de Grocy, n'écrit
  rien.
- `homepage_papra_api_key` (`application`) : Papra, documents, ajoutés depuis
  7 jours, sans étiquette (lus par `apps-summary`). Papra, compte de Sylvain,
  Paramètres → Clés d'API → Créer : permissions **organizations:read** et
  **documents:read** seules, sans expiration ; la clé (`ppapi_…`) n'est affichée
  qu'une fois.
- `homepage_dawarich_api_key` (`application`) : Dawarich, km du mois, km et pays
  de l'année (lus par `apps-summary`). Dawarich, compte de Sylvain, Paramètres →
  Compte → clé d'API (une seule par compte, qui écrit aussi des points : risque
  accepté). Rotation : « Générer une nouvelle clé », puis reconfigurer l'appli
  mobile qui l'utilise.
- `homepage_freshrss_api_password` (`application`) : FreshRSS (lien FreshRSS),
  non lus, abonnements. Mot de passe d'API du compte
  `homepage_freshrss_username` (`host_vars/docker`), puis l'API activée dans
  l'administration, dans cet ordre : voir ci-dessous.
- `homepage_victoria_logs_password` (`application`) : Supervision, CrowdSec
  (alertes 24 h, IP bannies) et Blocky (requêtes et blocages 24 h, Pi et LXC),
  comptés dans VictoriaLogs. Aucune interface : `openssl rand -base64 32`
  (32 caractères au moins). Le rôle `victoria_logs` en fait le compte vmauth
  `homepage` (route `/select/logsql/stats_query` seule, flux imposés : conteneur
  `crowdsec` de Pangolin, `blocky-check.service` du Pi et du LXC newt) :
  déployer `ansible-playbook docker.yml --tags victoria_logs,homepage`, le compte
  avant la carte.

FreshRSS : le rôle `rss` coupe l'API à chaque passage tant que la clé
`homepage_freshrss_api_password` n'existe pas (`rss_api_enabled`). Ordre :

1. FreshRSS, compte de Sylvain, Profil → « Mot de passe de l'API » :
   `openssl rand -base64 32`, enregistrer ; `sops set` de la même valeur.
2. `homepage_freshrss_username: <nom du compte FreshRSS>` dans
   `ansible/host_vars/docker/variables.yaml` (PR).
3. `ansible-playbook docker.yml --tags rss,homepage` : `rss` cesse de couper
   l'API, `homepage` rend le widget.
4. FreshRSS, Administration → Authentification → cocher « Autoriser l'accès
   par API », enregistrer. Avant l'étape 3, le prochain passage de `rss` la
   recouperait.

Pangolin n'ouvre aucun chemin vers `/api/greader.php` : seul ce qui est sur
newt (Homepage) l'atteint sans le SSO. Retrait : supprimer la clé, puis
`--tags rss,homepage` recoupe l'API.

Proxmox (sur l'hôte, en root ; `pveum`, aucun mot de passe : l'utilisateur
n'ouvre pas de session) :

```bash
pveum user add homepage@pve --comment "Widget Homepage, lecture seule"
pveum acl modify / --users homepage@pve --roles PVEAuditor
pveum user token add homepage@pve homepage --privsep 1
pveum acl modify / --tokens 'homepage@pve!homepage' --roles PVEAuditor
```

`token add` affiche le secret une seule fois : `homepage_proxmox_token_id` =
`homepage@pve!homepage`, `homepage_proxmox_token_secret` = la valeur
affichée. Rotation : `pveum user token remove homepage@pve homepage`, puis
les deux dernières commandes et `sops set` du nouveau secret (l'identifiant
ne change pas). Pas dans `tofu/proxmox` : son state, même chiffré, ne sert qu'à
l'inventaire et au plan, et Ansible ne lit que celui de `pangolin_config`.

Pangolin : le widget appelle `https://pangolin-api.sylvain.cloud/v1` depuis
la VM docker, donc depuis l'IP publique de la maison ; l'API d'intégration
est derrière l'allowlist Traefik `int-api-allowlist` (clé sops
`pangolin_api_allowed_ips`) : vérifier que cette IP y est
(`sops decrypt --extract '["pangolin_api_allowed_ips"]' secrets/ansible.sops.yaml`,
sur le poste) avant de conclure à une mauvaise clé. L'organisation vient de
l'output `homepage_pangolin_org` de `tofu/pangolin_config` (apply requis).

### Compte d'administration d'une appli

Mots de passe des comptes admin (`*_admin_password`,
`beszel_admin_password`…). La plupart des
applis ne lisent ce mot de passe qu'à la création du compte : changer
d'abord le mot de passe **dans l'appli** (son interface, ou sa commande
d'administration), puis `sops set`, puis le playbook du rôle pour que le
compose et le SOPS disent la même chose. `beszel_admin_password` ne sert
plus qu'au premier démarrage du hub : le compte ouvre par Pocket ID, et le
rôle écrit les alertes en superuser (mot de passe dérivé de
`beszel_hub_private_key`, qui le fait suivre à sa rotation).

### ntfy

Les comptes et jetons sont déclarés dans `server.yml` (rôle `ntfy`), que
ntfy relit à chaque démarrage : aucune commande dans l'appli.

- Jeton d'un producteur (`ntfy_scripts_token`,
  `ntfy_github_token`, `ntfy_canary_token`, `ntfy_healthlog_token`, `ntfy_mediamanager_token`, `ntfy_guestroll_token`, `ntfy_ardoise_token` dans `secrets/ansible.sops.yaml`, `ntfy_uptime_kuma_token` dans le fichier
  racine) : `printf 'tk_%s' "$(openssl rand -hex 15 | cut -c1-29)"`, puis
  `sops set --value-stdin` (valeur en JSON). Pour `ntfy_uptime_kuma_token`,
  `tofu apply` dans `tofu/pangolin_config` d'abord (la notification Uptime
  Kuma, les alertes de Pangolin de `alerts.tf` et la sortie que relit
  `pangolin.yaml`). Puis
  `ansible-playbook pangolin.yaml --tags ntfy` (ntfy tourne sur la VM
  Pangolin, ADR 0037). Enchaîner les deux : entre eux, ntfy refuse les
  alertes d'Uptime Kuma, et celles des applis, sur ntfy seul, se perdent
  sans que rien ne le signale. Pour `ntfy_scripts_token`, aussi
  `ansible-playbook pve.yml --tags vzdump_restore_test,update_notify` (test
  de restauration vzdump, mises à jour en attente), sans quoi leurs moniteurs
  passent au rouge au passage suivant ; demo-planning (jamais lancé par la CI)
  garde l'ancien jeton dans son vérificateur de mises à jour jusqu'à
  `ansible-playbook demo-planning.yml --tags update_notify` (publication en
  401, sans moniteur pour le voir) ; les autres scripts prennent le
  nouveau à la main. Pour `ntfy_github_token` (tout ce que publie la CI),
  `tofu -chdir=tofu/github apply` : secret `NTFY_GITHUB_TOKEN` de
  l'environnement `ntfy-github` (Trivy). L'ancien jeton
  cesse de marcher au redémarrage de ntfy.
- `ntfy_sylvain_password` et son hash `ntfy_sylvain_password_hash` changent
  ensemble : `openssl rand`, `htpasswd -niBC 10 x` (mot de passe sur
  l'entrée standard, garder ce qui suit `x:`), `sops set` des deux, le
  playbook, puis le nouveau mot de passe dans l'appli du téléphone.
- `ntfy_publisher_password_hash` : hash d'un mot de passe tiré et jeté (les
  producteurs n'entrent que par jeton) ; le refaire de même, sur incident
  seulement.
- Pocket ID ([pocket-id.md](pocket-id.md)) : `pocket_id_encryption_key`
  (`ansible.sops.yaml`, `encryption`, sur incident seulement) ne se tourne pas à
  la légère, Pocket ID chiffre ses clés de signature avec : `encryption-key-rotate`
  dans le conteneur d'abord, puis la clé SOPS, puis `pangolin.yaml --tags pocket_id`
  (« Secours » de pocket-id.md).

  Les secrets des clients OIDC (Homebox, Pangolin…) ne sont pas dans SOPS : ce
  sont des `random_password` de `tofu/pangolin_config/pocket_id.tf`. Pour en
  tourner un :
  `tofu apply -replace='random_password.pocket_id_client["<appli>"]'` dans
  `tofu/pangolin_config`, puis, selon l'appli :

  | Client (`<appli>`) | Après l'apply |
  |---|---|
  | `homebox` | `docker.yml --tags homebox` |
  | `pangolin` | rien : Pangolin reçoit le sien dans le même apply |
  | `beszel` | ressaisir le secret dans l'admin PocketBase du hub ([pocket-id.md](pocket-id.md)) ; aucun rôle ne le relit |
  | `immich`, `wishlist` | ressaisir le secret (`tofu output -raw pocket_id_<appli>_client_secret`) dans leur interface |
  | `karakeep`, `papra`, `yamtrack`, `openwebui` | `docker.yml --tags <appli>` : le rôle relit la sortie |
  | `mediamanager` | `nas.yml --tags mediamanager`, à la main (jamais par la CI) |
  | `jellyfin` | `nas.yml --tags jellyfin`, à la main (le XML du greffon est réécrit, liens des comptes gardés) |
  | `nextcloud` | `docker.yml --tags nextcloud` (le rôle rejoue `occ user_oidc:provider`) |
  | `proxmox` | `pve.yml --tags pve_oidc`, à la main (`pveum realm modify` reposé à chaque passage) |
  | `victoria-logs` | `docker.yml --tags victoria_logs` (vmauth relit `auth.yml`) ; son secret de cookie SSO est dérivé de la graine `app_secrets_seed` (pas de clé sops) : en changer ne coupe que les connexions en cours |
  | `rss` (FreshRSS) | `docker.yml --tags rss` (clé de session dérivée de la graine `app_secrets_seed`) |
  | `flip-planning` | `tofu apply` de `pangolin_config`, puis aussitôt celui de `tofu/keycloak_planning` (le secret de l'IdP `pocket-id` du realm en vient par `terraform_remote_state`) ; entre les deux, le bouton « Pocket ID » est refusé |
  | `wiki` (BookStack) | `docker.yml --tags wiki` |
  | `actual` | ressaisir le secret dans son interface |

  Les tuiles vitrine n'ont pas de secret.
- `ntfy_scripts_token` sert aussi au résumé CrowdSec hebdomadaire de Pangolin
  (`/etc/crowdsec-summary/env`) : après sa rotation,
  `ansible-playbook pangolin.yaml --tags pangolin`, aux pièges maison
  (rôle `canary`) : `ansible-playbook 00-setup.yaml --tags canary`, au
  rapport des coûts (`/etc/cost-report.env`, rôle `cost_report`) :
  `ansible-playbook docker.yml --tags cost_report`, sans quoi le rapport du
  1er échoue (HTTP 401, `journalctl -u cost-report`), et au contrôle de la clé
  de CI (rôle `ci_key_audit`) : `ansible-playbook docker.yml --tags ci_key_audit`,
  sans quoi ses alertes ntfy échouent en 401 sans que rien ne le montre avant la
  première (reste le moniteur, donc Telegram). Aux trois liens Karakeep du
  dimanche (`/etc/karakeep-reread.env`) aussi :
  `ansible-playbook docker.yml --tags karakeep`, sans quoi l'envoi échoue en
  401 (`journalctl -u karakeep-reread`).
- `ntfy_scripts_token` est aussi copié sur le PC de Sylvain
  (`~/.config/scan-secrets/ntfy-token`, 0600, posé à la main, rôle `scan_secrets`
  des dotfiles) : après sa rotation, y remettre le nouveau, sans quoi les alertes
  de ce contrôle n'arrivent plus sur le téléphone.
- `ntfy_canary_token` est dans l'URL du webhook de chaque jeton
  Canarytokens.org : après sa rotation, refaire l'URL
  (`ansible/roles/canary/README.md`, « Webhook vers ntfy ») et la coller
  dans la page de gestion de chaque jeton.
- `ntfy_healthlog_token` est aussi saisi dans HealthLog
  (`/settings/notifications`, carte ntfy) : après sa rotation, l'y recoller et
  envoyer un test. Cinq échecs d'affilée d'ici là coupent le canal : le
  réactiver sur la carte (`ansible/roles/healthlog/README.md`).
- `ntfy_mediamanager_token` est rendu dans le `config.toml` de MediaManager :
  après sa rotation, déployer `pangolin.yaml --tags ntfy` puis
  `nas.yml --tags mediamanager`.
- `ntfy_ardoise_token` est aussi lu par le rôle `ardoise` (`.env`) : après sa
  rotation, `pangolin.yaml --tags ntfy` puis `docker.yml --tags ardoise`.
- `ntfy_guestroll_token` est aussi saisi dans Guestroll (Réglages, Webhooks,
  dans l'URL en `?auth=`) : après sa rotation, `pangolin.yaml --tags ntfy`,
  puis y recoller l'URL (`ansible/roles/guestroll/README.md`) et « Test ».

### Jetons pièges

`canarytokens` (`secrets/ansible.sops.yaml`, rôle `canary`) : des clés AWS
factices de canarytokens.org, une ou deux par hôte. Rien à protéger en
elles-mêmes ; une clé qui a sonné, ou trop vieille, se remplace : nouveau
jeton sur canarytokens.org (type AWS keys, même mémo, même webhook),
désactiver l'ancien depuis sa page de gestion, `sops set`, puis
`ansible-playbook 00-setup.yaml --tags canary --limit <hôte>`.

### Identifiants Newt

`newt_docker_client_secret`, `newt_pi_client_secret` (sites créés dans
l'interface, contrairement à flip, proxmox-lxc et nas dont les identifiants
viennent du state de `pangolin_config`) : interface Pangolin, Sites, le
site, régénérer les identifiants. `sops set` de l'id et du secret, puis
`ansible-playbook docker.yml --tags newt` (ou `pi.yml`). Le site est hors
ligne entre la régénération et le redémarrage de Newt : à faire hors des
heures d'usage.

### URL push Uptime Kuma

`*_healthcheck_url` du fichier Ansible : régénérer le jeton push du
moniteur dans Uptime Kuma (ou, pour un moniteur déclaré dans
`tofu/pangolin_config`, le recréer), `sops set`, le playbook du rôle, et
attendre un push « up ».

### Uptime Kuma

`UPTIMEKUMA_PASSWORD` (fichier racine, provider de `tofu/pangolin_config`) :
changer le mot de passe du compte dans Uptime Kuma (Settings → Security),
`sops set`, puis un `plan` vide de `tofu/pangolin_config` (après
`mise run provider-fork` et `tofu init` du module, voir « Clé API Pangolin »).

### Compte SMTP Infomaniak

`pangolin_smtp_pass` (fichier Ansible : msmtp du rôle `security`, Pangolin
et les applis qui envoient des mails) : nouveau mot de passe du compte dans
Infomaniak, `sops set`, puis les playbooks qui réécrivent ces identifiants,
depuis `ansible/` :

- `security` (msmtp) sur chaque hôte : `docker.yml`, `flip.yml`,
  `pangolin.yaml`, `pi.yml` et `lxc.yml` avec `--tags security` ;
- `pangolin.yaml --tags pangolin,pocket_id` (config de Pangolin, Pocket ID) ;
- `docker.yml --tags monica_crm,dawarich,healthlog,karakeep,wishlist,papra` ;
- `flip.yml --tags openpost` ;
- `demo-planning.yml --tags guestroll`, à la main.

Aucun `apply` de `pangolin_config` n'est nécessaire : aucun `.tf` ne lit
`pangolin_smtp_pass`. Vérifier par un envoi de test sur
chaque hôte : `printf 'Subject: test msmtp\n\nok\n' | sudo msmtp root`
(`--tags beszel_alerts_test` ne teste que le canal Telegram de Beszel (clés
`beszel_telegram_*` présentes), et le SMTP de Beszel est réglé dans son interface, pas par
cette clé). Uptime Kuma n'envoie plus de mail (Telegram et
ntfy depuis le 2026-10-29) : ses clés `smtp_user`, `smtp_pass` et
`le_email` ont été retirées du fichier racine.

### Relève e-mail de Papra

`papra_intake_imap_password` (fichier Ansible ; `papra_intake_imap_user`,
l'adresse, est un identifiant) : mot de passe d'application de l'adresse de
relève (Infomaniak, Manager > Service Mail > l'adresse > Mots de passe
d'application). En créer un nouveau, le poser par `sops set --value-stdin`
comme dans les règles communes (fichier `secrets/ansible.sops.yaml`, clé
`papra_intake_imap_password`), puis `ansible-playbook docker.yml --tags
papra`, et révoquer l'ancien. Vérifier :
`sudo systemctl start papra-intake.service` puis
`journalctl -u papra-intake -n 20` (« Relève terminée », pas d'échec de
LOGIN). Détail : `ansible/roles/papra/README.md`.

### Appli développeur Withings (HealthLog)

Hors SOPS et hors inventaire de rotation : le Client ID et le Client Secret
de l'appli Withings (Partner Hub, callback
`https://sante.sylvain.cloud/api/withings/callback`) sont saisis dans
HealthLog (Paramètres → Intégrations → Withings), chiffrés en base, copie
dans KeePassXC. Sur fuite seulement : régénérer le secret dans le Partner
Hub, le recoller dans HealthLog, puis **Déconnecter** et **Connecter
Withings** (nouveaux jetons). Détail : `ansible/roles/healthlog/README.md`.

### Clé API Anthropic (HealthLog)

Hors SOPS et hors inventaire de rotation : la clé est saisie dans HealthLog
(`/settings/ai`, fournisseur Anthropic), chiffrée en base, copie dans KeePassXC
(« Anthropic — HealthLog »). Sur fuite seulement : créer une nouvelle clé dans
la console Anthropic, la coller dans `/settings/ai`, vérifier avec **Tester le
fournisseur actif**, puis révoquer l'ancienne. Détail :
`ansible/roles/healthlog/README.md`, « Claude (API) ».

### Code PIN Immich

`immich_pin` du fichier racine est le PIN de la ressource Pangolin d'Immich
(`tofu/pangolin_config/website_immich.tf`) : nouveau PIN par `sops set`,
`pincode_wo_version` + 1 dans ce fichier (sans cela rien n'est envoyé et le
plan reste vide), puis `tofu apply` de `pangolin_config`. C'est la seule copie : celle du
fichier Ansible, lue par rien, a été retirée le 2026-10-28.

### Code PIN Flip Planning

`flip_planning_pin` du fichier racine est le PIN de la ressource Pangolin de
Flip Planning (`tofu/pangolin_config/website_flip_planning.tf`) : nouveau PIN
par `sops set`, `pincode_wo_version` + 1 dans ce fichier (sans cela rien n'est
envoyé et le plan reste vide), puis `tofu apply` de `pangolin_config`.

### Code PIN Neonova

`neonova_pin` du fichier racine est le PIN des ressources Pangolin de la démo,
de l'aperçu de production et du site d'outils (`tofu/pangolin_config/website_neonova.tf`), donné au client : nouveau PIN par
`sops set`, `pincode_wo_version` + 1 sur les trois ressources de ce fichier (sans
cela rien n'est envoyé et le plan reste vide), puis `tofu apply` de
`pangolin_config`.

### Code PIN et image de la vitrine asso

`vitrine_asso_pin` du fichier racine est le PIN de la ressource Pangolin de la
démo (`tofu/pangolin_config/website_vitrine_asso.tf`), donné aux membres de
l'association : nouveau PIN par `sops set`, `pincode_wo_version` + 1 dans ce
fichier, puis `apply` de `tofu/pangolin_config`. `vitrine_asso_image`
(`secrets/ansible.sops.yaml`) n'est pas un secret à faire tourner : c'est le
nom de l'image, gardé hors du dépôt public.

### Jeton GHCR Neonova

`neonova_ghcr_token` (`secrets/ansible.sops.yaml`) tire l'image privée
`ghcr.io/neonova-services/neonova-site` sur la VM docker (rôle `neonova`). C'est un
PAT classic du compte `neonova_ghcr_user`, portée `read:packages` seule (les jetons
fine-grained ne lisent pas les packages) : il lit tous les packages que ce compte
peut lire, pas seulement celui-là. Nouveau jeton sur GitHub (Settings → Developer
settings → Personal access tokens → Tokens (classic)), `sops set`, bump du
sous-module, puis `ansible-playbook docker.yml --tags neonova,vitrine_asso` (ou la fusion) : le
redémarrage de `dc@neonova` retire l'image avec le nouveau jeton. Révoquer l'ancien
ensuite.

### Secrets du site sylvain.dev

`SITE_PAGES_DEPLOY_HOOK`, `SITE_WEBMENTION_IO_TOKEN`, `SITE_SONAR_TOKEN`
(fichier racine, `tofu/site`) : nouveau deploy hook dans le projet Pages
(puis supprimer l'ancien), nouveau jeton webmention.io, nouveau jeton
SonarCloud (My Account → Security, puis révoquer l'ancien). `sops set`,
`tofu apply` de `tofu/site`, et le build quotidien suivant doit passer.

`SITE_MASTODON_TOKEN`, `SITE_BLUESKY_APP_PASSWORD` (fichier racine,
`tofu/site` : secrets GitHub du workflow *Syndicate* du dépôt site) : nouveau
jeton dans l'application Mastodon de bdx.town (Préférences → Développement,
« Régénérer le jeton d'accès »), nouveau mot de passe d'application Bluesky
(puis supprimer l'ancien). `sops set`, `tofu apply` de `tofu/site`, puis le
workflow *Syndicate* en `dry_run`.

`SITE_FRESHRSS_OPML_URL` (fichier racine, `tofu/site` : secret Pages
`FRESHRSS_OPML_URL` de production, l'export OPML de FreshRSS lu par la page
« following ») : l'URL porte le jeton de requête de l'utilisateur FreshRSS
(`t=`), à régénérer dans FreshRSS (Configuration → Partage), `sops set`, puis
`apply` de `tofu/site` et un nouveau déploiement Pages. Le jeton d'accès
Pangolin (`rss_site_build_access_token`) se renouvelle à part : `tofu apply
-replace=pangolin_resource_access_token.rss_site_build` dans
`tofu/pangolin_config`, puis `apply` de `tofu/site` (il lit cette sortie).

`SITE_TREK_API_KEY` (fichier racine, `tofu/site` : secret Pages
`TREK_API_KEY` de production, lu par la page `/voyages/`) : nouvelle clé dans
TREK (Settings > Integrations > API Keys, portées « stats », « trips » et « places »), `sops set`,
`apply` de `tofu/site`, puis un nouveau déploiement Pages. Le jeton d'accès
Pangolin (`trek_site_build_access_token`) se renouvelle à part : `tofu apply
-replace=pangolin_resource_access_token.trek_site_build` dans
`tofu/pangolin_config`, puis `apply` de `tofu/site`.

`SITE_KARAKEEP_API_KEY` (fichier racine, `tofu/site` : secret Pages
`KARAKEEP_API_KEY` de production, lu par la page `/liens/`) : nouvelle clé dans
Karakeep (Paramètres > Clés d'API ; elle vaut le compte entier), `sops set`,
`apply` de `tofu/site`, puis un nouveau déploiement Pages, et supprimer
l'ancienne clé dans Karakeep. Le jeton d'accès Pangolin (sortie
`karakeep_site_build`) se renouvelle à part : `tofu apply
'-replace=pangolin_resource_access_token.karakeep_site_build["site-build"]'`
dans `tofu/pangolin_config`, puis `apply` de `tofu/site`.
`SITE_KARAKEEP_LIST_ID` n'est pas un secret (l'identifiant de la liste, dans le
chemin de la règle Pangolin) : il ne se renouvelle pas, mais si la liste est
recréée dans Karakeep, la nouvelle valeur se pose dans cette clé, puis `apply` de
`tofu/pangolin_config` (la règle prend le nouveau chemin), de `tofu/site`, et un
nouveau déploiement Pages.

`SITE_DAWARICH_API_KEY` (fichier racine, `tofu/site` : secret Pages
`DAWARICH_API_KEY` de production, lu par la page `/today/`) : nouvelle clé dans
Dawarich (régénérée depuis le compte ; elle vaut le compte entier, historique de
localisation compris), `sops set`, `apply` de `tofu/site`, puis un nouveau
déploiement Pages. Le jeton d'accès Pangolin (`dawarich_site_build_access_token`)
se renouvelle à part : `tofu apply
-replace=pangolin_resource_access_token.dawarich_site_build` dans
`tofu/pangolin_config`, puis `apply` de `tofu/site`.

`SITE_SETLISTFM_API_KEY` (fichier racine, `tofu/site` : secret Pages
`SETLISTFM_API_KEY` de production, lu par la page `/concerts/`) : nouvelle clé
sur <https://www.setlist.fm/settings/api>, `sops set`, `apply` de `tofu/site`,
puis un nouveau déploiement Pages. La clé ne donne qu'un accès en lecture à
des données publiques.

### Mot de passe de sylvain sur les hôtes

`host_user_password_hash` (le mot de passe sudo de `sylvain`) :
`mise run generate_password`, le hash par `sops set`, puis
`ansible-playbook 00-setup.yaml --tags setup`. `pangolin_password` (fichier
racine) est le même genre de hash, posé par cloud-init seulement à la
création de Pangolin (`user_data`, ignoré ensuite) : voir la section
suivante.

### Mot de passe de reconstruction de Pangolin

`pangolin_password` ne sert qu'à une reconstruction de Pangolin
([reconstruction-pangolin.md](reconstruction-pangolin.md)) : le remplacer
par le hash courant de `host_user_password_hash` suffit, aucun apply (le
`user_data` est dans `ignore_changes`).

### Clé du hub Beszel

`beszel_hub_private_key` et `beszel_hub_public_key` vont ensemble : une
nouvelle paire ed25519 générée dans un répertoire temporaire en mémoire
(`/dev/shm`), les deux par `sops set`, puis le hub (`docker.yml --tags
beszel`) et l'agent de **chaque** hôte (`--tags beszel_agent` de docker,
pi, flip, pangolin, lxc, nas et pve) : un agent qui garde l'ancienne clé
publique refuse le hub.

### Bouncer CrowdSec

`pangolin_crowdsec_bouncer_key` : voir [crowdsec.md](crowdsec.md)
(« Rotation de la clé du bouncer »).

## Graine des secrets d'appli (`app_secrets_seed`)

33 secrets de 17 rôles ne sont dans aucune clé SOPS : chacun vaut
`sha256(app_secrets_seed ~ étiquette)` (`defaults/main.yml` du rôle).
`app_secrets_seed` (`ansible/group_vars/all/variables.yml`) vaut la clé SOPS
`app_secrets_master` si elle existe, sinon `backup_passphrase`
([ADR 0034](../adr/0034-graine-des-secrets-d-appli.md)). Tant que la clé
n'existe pas, ou qu'elle égale `backup_passphrase`, aucune valeur ne change.

**Trois temps** (la séparation n'est réelle qu'au troisième) :

1. *Fait par la PR de l'ADR 0034* : les rôles lisent `app_secrets_seed`. Rien
   ne change sur les hôtes.
2. *Fait* : `app_secrets_master` créée dans `secrets/ansible.sops.yaml` avec **la même
   valeur** que `backup_passphrase`, et son entrée dans
   `secrets/secrets-rotation.yaml` (`kind: encryption`, sans échéance : sur
   incident seulement). Contrôle : `--check` de `docker.yml`, `flip.yml`,
   `nas.yml` et `demo-planning.yml` (les quatre qui dérivent ; les deux derniers
   ne passent jamais par la CI) : aucune tâche `changed` sur les `.env`,
   `compose.yaml` et `config.toml` (rendus en `diff: false`, `--diff` n'en
   montre rien).
3. Plus tard, sur incident ou à la prochaine rotation de `backup_passphrase` :
   tourner celle-ci (section suivante) **sans toucher** `app_secrets_master`.
   Les dérivés ne bougent pas, la passphrase Borg change seule. Tourner la
   graine elle-même (`app_secrets_master`) ne se fait qu'après avoir figé
   dans SOPS les quatre clés qui chiffrent des données (`healthlog_encryption_key`,
   `trek_encryption_key`, `openpost_encryption_key`, `monica_crm_app_key`,
   valeur actuelle recalculée comme dans [healthlog.md](healthlog.md)) et prévu
   les `ALTER USER`.

**Où la graine est absente.** De l'environnement GitHub `restore-test`
(`tofu/github/environments.tf` ne lit que `backup_passphrase`) :
`restore_test.py` ne dérive rien, il n'a besoin que de `BORG_PASSPHRASE`. Pas
des hôtes : un seul `ansible.sops.yaml`, lu en entier par chaque playbook, donc
Pangolin et le Pi la reçoivent sans en dériver rien (`docker`, flip, demo-planning
et le NAS s'en servent). Une séparation par hôte
demanderait un second fichier SOPS : non fait.

| Rôle | Variable | Étiquette | Effet d'un changement de graine |
|---|---|---|---|
| dawarich | `dawarich_db_password` | `-dawarich-db` | mot de passe de base : `ALTER USER` avant le déploiement ([mot-de-passe-base.md](mot-de-passe-base.md)) |
| dawarich | `dawarich_secret_key_base` | `-dawarich-secret-key-base` | sessions Rails perdues |
| dawarich | `dawarich_jwt_secret_key` | `-dawarich-jwt-secret` | jetons JWT invalidés (reconnexion) |
| dawarich | `dawarich_auth_jwt_secret_key` | `-dawarich-auth-jwt-secret` | idem |
| flip_planning | `flip_planning_app_db_password` | `-flip_planning-app-db` (démo : `-demo_planning-app-db`) | rien à préparer : le service `db-roles` repose le mot de passe de `planning_app` à chaque démarrage ; redéployer `flip.yml` et `demo-planning.yml` |
| healthlog | `healthlog_db_password` | `-healthlog-db` | `ALTER USER` avant |
| healthlog | `healthlog_encryption_key` | `-healthlog-encryption` | **données illisibles** (jetons Withings, intégrations, coffre de documents), HealthLog refuse de démarrer : figer d'abord |
| healthlog | `healthlog_api_token_hmac_key` | `-healthlog-api-token-hmac` | tous les jetons d'API `hlk_…` invalidés |
| healthlog | `healthlog_withings_webhook_secret` | `-healthlog-withings-webhook` | URL du webhook changée : déconnecter Withings avant, reconnecter après |
| guestroll | `guestroll_admin_password` | `-guestroll-admin` | mot de passe du compte local `admin` (secours) recalé au redémarrage ; le relire dans le `.env` |
| guestroll | `guestroll_session_secret` | `-guestroll-session` | sessions perdues, invités compris (ils ne peuvent plus retirer leurs envois) : pas pendant un événement |
| homebox | `homebox_api_key_pepper` | `-homebox-api-key-pepper` | clés d'API émises invalidées |
| jellystat | `jellystat_db_password` | `-jellystat-db` | `ALTER USER` avant |
| jellystat | `jellystat_jwt_secret` | `-jellystat-jwt` | déconnexion seulement |
| karakeep | `karakeep_nextauth_secret` | `-karakeep-nextauth` | sessions perdues |
| karakeep | `karakeep_meili_master_key` | `-karakeep-meili` | clé maîtresse de Meilisearch changée : relue au redémarrage du conteneur (index gardé, effet non éprouvé) |
| mediamanager | `mediamanager_db_password` | `-mediamanager-db` | `ALTER USER` avant (NAS, à la main) |
| mediamanager | `mediamanager_token_secret` | `-mediamanager-token` | sessions perdues |
| mediamanager | `mediamanager_qbittorrent_password` | `-mediamanager-qbittorrent` | le mot de passe de l'interface qBittorrent n'est posé qu'une fois (README du rôle) |
| mediamanager | `mediamanager_prowlarr_api_key` | `-mediamanager-prowlarr` | suit au déploiement (Prowlarr et `config.toml`) |
| monica_crm | `monica_crm_app_key` | `-monica-crm-app-key` | **réglages chiffrés de l'espace d'administration et sessions illisibles** (`APP_KEY` de Laravel) : figer d'abord |
| monica_crm | `monica_crm_db_password` | `-monica-crm-db` | `ALTER USER` avant |
| nas_proxy | `nas_proxy_oauth2_cookie_secret` | `-nas-proxy-oauth2-cookie` | sessions de l'oauth2-proxy perdues |
| openpost | `openpost_jwt_secret` | `-openpost-jwt` | sessions perdues |
| openpost | `openpost_encryption_key` | `-openpost-enc` | **identifiants des réseaux sociaux enregistrés illisibles** (à ressaisir, [openpost-reseaux-sociaux.md](openpost-reseaux-sociaux.md)) : figer d'abord |
| openwebui | `openwebui_secret_key` | `-openwebui-secret-key` | sessions perdues, **et les enregistrements OAuth des connecteurs MCP de Monica et HealthLog, chiffrés avec `WEBUI_SECRET_KEY`, deviennent illisibles** (clients à réenregistrer à la main, README du rôle) : figer d'abord, ou prévoir de les refaire |
| openwebui | `openwebui_searxng_secret_key` | `-searxng` | jetons de formulaire SearXNG : sans effet visible |
| papra | `papra_auth_secret` | `-papra-auth-secret` | tout le monde déconnecté |
| rss | `rss_oidc_crypto_key` | `-freshrss-oidc` | sessions OIDC de FreshRSS perdues |
| trek | `trek_encryption_key` | `-trek-encryption` | **données illisibles** (clés d'API, secrets MFA, SMTP chiffrés par TREK) : figer d'abord |
| victoria_logs | `victoria_logs_oidc_cookie_secret` | `-vmauth-sso-cookie` | sessions SSO perdues |
| victoria_logs | `victoria_logs_mcp_token` | `-victoria-logs-mcp` | jeton du serveur MCP changé (redéployer `victoria_logs` puis `openwebui`) |
| yamtrack | `yamtrack_secret` | `-yamtrack-secret` | sessions et jetons signés Django invalidés |

## Mots de passe de base (sur incident)

Pas d'échéance : `kind: database`, la date sert de mémoire. La procédure
complète, avec ses pièges (un mot de passe lu à l'initdb seulement), est
dans [mot-de-passe-base.md](mot-de-passe-base.md).

## Clés de chiffrement (sur incident)

Pas d'échéance non plus : les tourner coûte une re-chiffrement ou une
déconnexion, et n'apporte rien sans fuite.

- `backup_passphrase` : chiffre les clés des dépôts borg. Sur fuite,
  `borg key change-passphrase` sur chaque dépôt (un par sous-compte de la
  Storage Box et par appli, avec l'ancienne valeur ; liste et essai jamais
  faits), puis la nouvelle valeur partout où elle est lue : `sops set` dans
  `ansible.sops.yaml` et bump, `tofu/github apply` (environnement
  `restore-test`), `--tags backup` du playbook de chacun des sept hôtes
  sauvegardés (`nas.yml`, `pve.yml`, `demo-planning.yml` : à la main, jamais en
  CI) ;
  changer la valeur SOPS avant les dépôts fait échouer les sauvegardes.
  Les 33 secrets d'appli dérivés n'en dépendent plus une fois la clé
  `app_secrets_master` créée (section précédente) ; tant qu'elle manque ou
  qu'elle a encore la valeur de `backup_passphrase`, tourner celle-ci les
  change tous (cas de la clé absente : la créer d'abord, avec l'ancienne
  valeur). Vérifier sans rien afficher que les deux clés diffèrent :
  `diff <(sops decrypt --extract '["backup_passphrase"]' secrets/ansible.sops.yaml | sha256sum) <(sops decrypt --extract '["app_secrets_master"]' secrets/ansible.sops.yaml | sha256sum)`
  (non joué). Si elles sont égales, une fuite de `backup_passphrase` expose
  aussi les secrets dérivés : tourner alors la graine, avec les précautions de
  la section précédente.
- `TF_VAR_state_encryption_passphrase` : chiffre les states de tous
  les modules sauf `tofu/pangolin_config` (qui a la sienne, ci-dessous ;
  `docs/conventions/opentofu.md`). `tofu/dns` et `tofu/github` déchiffrent aussi celui de
  `tofu/pangolin` avec la même passphrase (leur `encryption.tf`) : leur lecture
  doit suivre la rotation, sinon leur plan échoue. Changer de passphrase passe par une
  méthode `fallback` du bloc `encryption` le temps d'un apply par module
  (documentation OpenTofu,
  « State encryption, key rotation »).
- `TF_VAR_pangolin_config_state_passphrase` (`secrets/secrets.sops.yaml`) et
  `tofu_state_passphrase` (`secrets/ansible.sops.yaml`) : **une seule valeur
  sous deux clés**, à tourner ensemble (la première est lue par tofu et mise,
  la seconde par Ansible et la CI), sinon la lecture des sorties échoue d'un
  côté ou de l'autre. Elle chiffre le state de `tofu/pangolin_config` et le
  déchiffrement qu'en font `tofu/site` et `tofu/github` (leur `encryption.tf`) ;
  la clé age de la CI la lit, d'où une passphrase distincte de la commune.
  Procédure par `fallback` : dans `tofu/pangolin_config`, `tofu/site` et
  `tofu/github`, mettre l'ancienne valeur en méthode de repli
  (`state`, `plan`, et `remote_state_data_source "pangolin_config"`), poser la
  nouvelle dans les deux clés SOPS (commit dans `secrets/`, bump du
  sous-module), `apply -refresh-only` de `pangolin_config` (réécrit le state
  avec la nouvelle clé), plans de `site` et `github`, puis retirer les replis
  (le test `state_encryption_has_no_fallback` de `tofu/pangolin_config`
  échoue tant qu'ils sont là : attendu, ne pas merger avant leur retrait).
  Piège : le state range le sel PBKDF2 sous le nom du `key_provider`
  (`key_provider.pbkdf2.pangolin_config`) ; le fournisseur de l'ancienne valeur
  garde ce nom, celui de la nouvelle en prend un autre, le même dans les trois
  modules (test `state_readers_share_the_key_provider_name` à suivre) ; essayer
  d'abord sur un state local factice.
  Mettre à jour `last_rotated` des deux entrées de `secrets-rotation.yaml`.
- `github_actions_sops_age_key` : voir
  [perte-cle-ou-poste.md](perte-cle-ou-poste.md) ; une nouvelle clé age ne
  protège que les versions futures du fichier, l'historique git reste
  lisible par l'ancienne : tourner aussi ce qu'elle ouvrait.
- Clés de session (`*_session_encryption_key`), secrets serveur
  (`pangolin_server_secret`) :
  `sops set` d'une valeur `openssl rand`, puis le
  playbook du rôle. Tous les utilisateurs sont déconnectés ; pour Pangolin,
  lire d'abord ce que chiffre son secret serveur dans sa documentation.
- `prod_planning_instance_secret_key` (`INSTANCE_SECRET_KEY` de Flip
  Planning, depuis la 5.2) : **ne se remplace pas comme une clé de session**.
  Elle chiffre les seconds facteurs et les secrets de webhook rangés en base :
  avec une autre valeur, l'application refuse de démarrer tant qu'un tel
  secret existe, et ceux-ci sont perdus. Sur incident seulement : sauvegarde
  de la base, suivre la procédure de changement de clé de la documentation de
  l'application (réenrôlement des seconds facteurs, secrets de webhook à
  ressaisir), puis `sops set` et `flip.yml --tags flip_planning`. En garder
  une copie hors du dépôt (coffre).
- `speedtest_tracker_app_key` : l'`APP_KEY` de Laravel, au format
  `base64:` suivi de 32 octets en base64
  (`valeur="base64:$(openssl rand -base64 32 | tr -d '\n')"`) : sans le
  préfixe, Laravel refuse de démarrer (clé de longueur invalide pour
  AES-256). Puis `docker.yml --tags speedtest_tracker`. Les sessions tombent
  et ce que l'appli a chiffré en base devient illisible : se reconnecter,
  revoir les canaux de notification (Settings > Notifications).

## Vérification

- Le workflow *Secrets rotation*, lancé à la main (`workflow_dispatch`),
  passe au vert et le moniteur « Rotation des secrets » est « up ».
- `git -C secrets log -p secrets-rotation.yaml` : chaque rotation a son commit, avec la
  date et `estimated: false`.
