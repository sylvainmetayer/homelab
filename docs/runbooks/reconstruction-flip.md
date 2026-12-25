# Reconstruction de flip depuis Borg

**Pour s'entraîner, suivre « [Exercice](#exercice-copie-jetable) » plus bas, jamais « Réparation »** : son étape 1 remplace le vrai serveur.

Joué le 25/12/2026 sur une copie jetable : base de la machine, applis, données
(étapes 3 à 5), environ 9 min de la création du serveur au dernier contrôle.
Jamais joué, parce que seul le vrai flip le permet : le NAT, le Newt et la clé
de sauvegarde de l'étape 3, et les étapes 1, 2, 6 et 7. Compter une heure.

```mermaid
flowchart TD
    A[flip perdu] --> B[Réparations de flip-injoignable.md épuisées ?]
    B -->|non| X[flip-injoignable.md]
    B -->|oui| P{Pangolin debout ?}
    P -->|non| RP[reconstruction-pangolin.md d'abord]
    P -->|oui| C[Archives flip_planning et openpost récentes dans Borg ?]
    C --> D[1 serveur, 2 clé d'hôte, 3 base : NAT d'abord, 4 applis à vide]
    D --> E[5 restaurer chaque instance, 6 --tags backup, 7 known_hosts par PR]
    E --> V[Vérification]
```

**Pas de reprise rapide par image Hetzner**, et c'est voulu : `backups = false` sur `hcloud_server.flip`, on n'active pas les
sauvegardes Hetzner de flip (quelques euros par mois). **Borg est la seule copie**
de Flip Planning (production) : un dépôt Borg abîmé ou une clé
`backup_passphrase` perdue, et il n'y a plus rien
([sauvegarde-et-restauration.md](sauvegarde-et-restauration.md), point 7, pour les
instantanés de la Storage Box).

## Symptôme

Le serveur `flip` est perdu ou irrécupérable (disque corrompu, compromission,
suppression) et [flip-injoignable.md](flip-injoignable.md) n'a pas suffi : Flip
Planning, OpenPost et Promptoramix sont hors ligne. flip n'a pas d'IP publique : la console
Hetzner est le seul accès hors réseau.

## Diagnostic

- Épuiser d'abord les réparations de [flip-injoignable.md](flip-injoignable.md)
  (route ou DNS effacés, Newt, console Hetzner, mode rescue).
- **Pangolin doit être debout** : flip lui doit son Internet (NAT), son accès
  SSH (rebond) et son Newt. Pangolin perdu aussi : d'abord
  [reconstruction-pangolin.md](reconstruction-pangolin.md).
- Les dépôts Borg se lisent depuis n'importe quel hôte avec le sous-compte en
  lecture seule `restore-test`
  ([méthode](sauvegarde-et-restauration.md#lire-un-depot-depuis-un-autre-hote-sous-compte-restore-test)) :
  vérifier que `flip_planning` et `openpost` ont une archive récente avant de
  détruire quoi que ce soit. Préalables communs (poste, clé age, SOPS,
  sous-module) : étage 1 de [perte-totale-maison.md](perte-totale-maison.md).
- Ce qui n'est **pas** dans Borg : Promptoramix (journal de coups, hors
  sauvegarde, `docs/matrice-des-donnees.md`). La démo publique de Flip Planning
  n'est plus sur flip : elle est sur le VPS netcup `demo-planning`, sans
  sauvegarde (ADR 0038), avec Guestroll ; sa reconstruction est
  [reconstruction-demo-planning.md](reconstruction-demo-planning.md) (hôte voisin :
  commandé à la main chez netcup, sans Tofu, un Borg qui ne porte que la base de Guestroll). Le Keycloak de production (`/auth`, déployé quand ses
  secrets existent) y est : l'archive `flip_planning` porte le dump de sa base
  avec celui de l'appli (`ansible/roles/flip_planning/tasks/main.yml`) ; le
  realm se reconstruit par `tofu/keycloak_planning`, pas les comptes ni les
  mots de passe, qui ne reviennent que par ce dump.

## Réparation

1. **Recréer le serveur** (`tofu/pangolin`). `hcloud_server.flip` porte
   `prevent_destroy = true` : le lever temporairement dans
   `tofu/pangolin/flip.tf`, puis

   ```bash
   cd tofu/pangolin
   tofu plan -replace=hcloud_server.flip    # relire : seul le serveur bouge
   tofu apply -replace=hcloud_server.flip   # Sylvain applique
   ```

   Remettre `prevent_destroy` ensuite. L'IP privée est fixe
   (`var.flip_server.private_ip`) : l'inventaire, la CI et `flip.internal` ne
   changent pas. La route NAT (`hcloud_network_route.nat`) vise Pangolin, pas
   flip : elle reste.

2. **Clé d'hôte** : relever l'empreinte depuis la **console Hetzner**
   (`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`), jamais par
   `ssh-keyscan`, puis remplacer la ligne `flip,10.0.1.10` et le commentaire
   d'empreinte dans `ansible/known_hosts`
   ([cle-hote-ssh-changee.md](cle-hote-ssh-changee.md)).

3. **Base de la machine : NAT, Docker, sécurité, Newt, clé de sauvegarde.**
   **Ordre imposé** : le NAT d'abord, parce que tout le reste (paquets, images,
   Newt) sort par Pangolin ; `nat_client` est le premier rôle de `flip.yml`.
   **Jamais `flip.internal`** pour Ansible : cette ressource passe par le Newt
   de flip, qu'un play redémarre (il couperait sa propre connexion) ; Ansible
   passe par le rebond de `inventory/hetzner.py`.

   ```bash
   cd ansible
   ansible-playbook flip.yml --tags setup --check --diff   # puis sans --check
   ansible-playbook 00-setup.yaml --limit flip             # paquets, clé github-actions.pub (sans elle la CI n'entre pas)
   ansible-playbook backup.yaml                            # autorise la nouvelle clé chez le sous-compte flip
   ```

   `--tags setup` ne pose aucune appli : le Newt reprend les identifiants du
   site `flip` lus dans le state de `pangolin_config` (`flip_newt_id` et
   `flip_newt_secret`, inchangés puisque le site Pangolin existe toujours) et
   se reconnecte seul. `backup.yaml` refuse tout si la clé d'un hôte manque :
   ici `-e '{"backup_storage_box_hosts": ["flip"]}'` (pas `--limit`), explication
   dans [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md), « Clé non autorisée ».

4. **Les applis, à vide, sans leur sauvegarde.**

   ```bash
   ansible-playbook flip.yml --skip-tags backup
   ```

   Les piles démarrent **vides**. `--skip-tags backup` ne dépose pas les configs
   borgmatic des applis : **ne pas passer `--tags backup` avant la
   restauration**, sinon une archive de bases vides s'ajoute aux dépôts de
   production et compte dans la rétention (c'est le piège de l'en-tête de
   `flip.yml`).

5. **Restaurer l'instance depuis Borg** (`flip_planning`, la production).
   Procédure de
   [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md) et de
   [../backup-restore.md](../backup-restore.md), à adapter : le dépôt n'a pas
   de configuration borgmatic sur la machine neuve (étape 4), donc l'`extract`
   et le `restore` se font avec le sous-compte `restore-test` en lecture seule
   ([méthode](sauvegarde-et-restauration.md#lire-un-depot-depuis-un-autre-hote-sous-compte-restore-test))
   ou après un `--tags flip_planning,backup` volontaire une fois
   la restauration faite. Pour chaque instance :

   - arrêter l'appli (`systemctl --user stop dc@flip_planning`), démarrer
     **la base seule** (`docker compose up -d postgres` dans
     `/opt/apps/<instance>` : `postgres` est le service du compose, son
     conteneur s'appelle `<prefixe>-db`), rejouer le dump PostgreSQL avec
     `pg_restore` ; `compose.yaml` est déjà reposé par
     l'étape 4, ne pas les recopier de l'archive ;
   - si le Keycloak de production est déployé, sa base est dans la même archive :
     la rejouer de même (service `keycloak-db`, conteneur `<prefixe>-keycloak-db`)
     avant de redémarrer l'appli ;
   - redémarrer l'appli par `dc@flip_planning` : le conteneur `db-roles` repose
     alors les droits du compte limité `planning_app`. Vérifier avec les
     animateurs et le planning réels.
   - **OpenPost** : remettre `data/`, avec le `.env` de l'archive si
     `app_secrets_seed` a changé, puis rejouer `data/backup/openpost.dump`
     dans le PostgreSQL embarqué (`ansible/roles/openpost/README.md`,
     « Sauvegarde »). Base vide : le premier compte créé devient administrateur,
     restaurer avant de laisser le foyer s'y connecter.

   Les sauvegardes de la nuit n'ont pas encore été reposées : la dernière
   archive saine reste celle d'avant la panne.

6. **Remettre la sauvegarde en route**, seulement une fois les données de chaque
   instance revenues :

   ```bash
   ansible-playbook flip.yml --tags backup
   ```

   Ce passage pose les configs borgmatic des applis, le `repo-create`
   (idempotent : les dépôts existent) et l'URL push des moniteurs « Backup … ».
   Il repère aussi les bases SQLite (aucune aujourd'hui sur flip ; pourquoi ce
   second passage : [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md), point 6).

7. **CI** : committer par PR la ligne de `ansible/known_hosts` (étape 2) avant le
   prochain déploiement. **Pas de merge qui déploie pendant la reprise** : ici
   `flip.yml` (règle et raison :
   [perte-totale-maison.md](perte-totale-maison.md#regles-valables-a-chaque-etage)).

## Exercice : copie jetable

Mêmes outils et même isolation que
[reconstruction-vm-docker.md](reconstruction-vm-docker.md) (serveur `role=drill`
sans réseau privé, Borg en lecture seule par `restore-test`, minuteur de
sauvegarde masqué, ni Newt ni rapport). Deux différences : `flip.yml` avec
`-e drill_source=flip`, et la sortie des conteneurs coupée **avant** de remettre
les données : un OpenPost restauré publierait pour de vrai les messages
programmés. Moins de 1 €. Ne fusionner aucune PR qui déploie pendant ce temps.

1. **Serveur**, le même type que flip ; le plan ne crée que trois objets :
   ```bash
   ip=$(curl -4 -s https://ifconfig.me)
   mise exec -- tofu -chdir=tofu/pangolin apply -var "drill={enabled=true,name=\"flip-drill\",server_type=\"cx23\",allowed_ssh_cidrs=[\"$ip/32\"]}"
   mise exec -- tofu -chdir=tofu/pangolin output -raw drill_known_hosts_line > ansible/known_hosts.drill
   ( umask 077; mise exec -- tofu -chdir=tofu/pangolin output -raw storage_box_restore_test_ssh_private_key > "$XDG_RUNTIME_DIR/drill_borg_key" )
   ```
2. **Base puis applis à vide** (2 min 15 et 1 min), depuis `ansible/` :
   ```bash
   D="-e drill_target=drill -e drill_source=flip -e docker_drill_key_file=$XDG_RUNTIME_DIR/drill_borg_key"
   ansible-playbook flip.yml $D --tags setup
   ansible-playbook flip.yml $D --tags app
   ```
3. **Couper la sortie des conteneurs**, sur la copie, en root. Le premier `wget`
   doit réussir et le second échouer, sinon s'arrêter là :
   ```bash
   docker exec openpost wget -q -T 5 -O /dev/null https://example.com && echo sort
   iptables -I DOCKER-USER -o "$(ip route show default | awk '{print $5}')" -j REJECT
   docker exec openpost wget -q -T 5 -O /dev/null https://example.com || echo coupé
   ```
   Un redémarrage de la copie efface cette règle : la reposer avant tout.
4. **Données** : `drill-restore-app flip_planning` (41 s, appli et Keycloak),
   puis `drill-restore-app openpost` et la commande `pg_restore` du
   [README d'OpenPost](../../ansible/roles/openpost/README.md) (31 s en tout).
5. **Contrôler** : conteneurs `healthy`, `planning_app` présent dans
   `pg_stat_activity`, et le nombre de lignes de chaque table comparé à la
   production. Résultat du 25/12/2026 : 426 tables identiques sur 429, les trois
   autres étant des files internes d'OpenPost, qui avaient avancé depuis la nuit.
6. **Détruire** : « Destruction » de
   [reconstruction-vm-docker.md](reconstruction-vm-docker.md#destruction-fait-partie-de-la-procedure).

## Vérification

```bash
cd ansible
mise run ssh_flip
systemctl --user list-units 'dc@*' --state=failed   # vide
curl -sSI https://deb.debian.org | head -1          # la sortie par Pangolin marche
```

- Le site `flip` est en ligne dans Pangolin ; l'URL de production
  de Flip Planning répond derrière leurs règles habituelles.
- Les moniteurs Uptime Kuma de flip sont verts (nat, mises à jour, sauvegardes).
- Le lendemain, le moniteur « Backup » de `flip_planning`
  est vert, et la nouvelle archive contient bien les dumps.
- `tofu plan` dans `tofu/pangolin_config` ne montre pas de dérive.

## Prévention

- Rejouer l'exercice une fois par an, ou après un changement de PostgreSQL.
- Pas d'image Hetzner pour flip (voulu) : le temps de reprise
  est celui d'une reconstruction complète.
- Surveiller les moniteurs « Backup » de flip : c'est la seule copie.
