# Reconstruction de la VM docker depuis Borg (copie jetable sur Hetzner Cloud)

Cette page sert deux fois : **l'exercice** (reconstruire toute la VM docker sur
un serveur Hetzner Cloud jetable, chronomètre en main, puis le détruire) et le
**sinistre réel** (étage 4 de [perte-totale-maison.md](perte-totale-maison.md),
quand ni l'hôte Proxmox ni l'archive vzdump n'existent plus). Elle ferme deux
trous écrits : « VM jamais restaurée » ([matrice des données](../matrice-des-donnees.md))
et « hébergeur provisoire : non préparé » (perte-totale-maison, étage 2).

Statut : **joué deux fois** (novembre 2026). Durée de référence : environ 40 min
de la création du serveur aux contrôles, dont ~8 min de restaurations seules
pour 17 applis (Nextcloud 80 à 100 s, Dawarich 80 à 90 s, Papra 10 s) et ~8 min
de tirage des images au premier passage de T3. Un sinistre réel sera plus lent :
la Storage Box était dans le même datacenter que la copie (47 s pour l'archive
de Nextcloud), le disque NVMe du cloud va plus vite que le SSD SATA de la
production, et le temps d'accès au Docker Hub varie.

**Données personnelles réelles sur le disque d'un hébergeur** (Nextcloud, photos
de lieux de Dawarich, documents de Papra, bases de toutes les applis) pendant
quelques heures. La destruction du serveur fait partie de la procédure, et se
vérifie (« Destruction »).

```mermaid
flowchart TD
    T0[T0 créer le serveur] --> T1[T1 clé d'hôte, inventaire]
    T1 --> T2[T2 base : --tags setup]
    T2 --> T3[T3 applis à vide, drill-check grocy, --tags app]
    T3 --> T4[T4 drill-restore-app par appli]
    T4 --> T5[T5 reconvergence --tags app]
    T5 --> T6[T6 drill-check + contrôle à l'œil]
    T6 --> T7[T7 détruire et vérifier]
```

## Symptôme

- Exercice : rien n'est en panne ; on veut savoir si la VM se reconstruit, et en
  combien de temps.
- Sinistre : la VM docker (id 100) et son archive vzdump sont perdues ; les
  applis sont à rendre aux foyers depuis les dépôts Borg de la Storage Box.

## Isolation de la production

Une copie mal isolée casse la production (un second Newt prend son trafic ; une
appli restaurée écrit au foyer avec les vrais identifiants). Chaque point, et où
il est tenu :

- **Un second Newt vole le site `docker`**
  - Garde : rôle `newt` exclu (`when: not drill_mode`) ; réseau `newt` créé sans Newt.
  - Preuve : `docker.yml`, rôle `docker_drill`.
- **Pangolin, DNS**
  - Garde : rien n'est créé : aucune ressource, aucun enregistrement. La copie n'a pas d'URL publique.
  - Preuve : aucun fichier `tofu/pangolin_config` ni `tofu/dns` touché.
- **Borg écrit chez la production**
  - Garde : sous-compte **restore-test** (lecture seule côté Storage Box) ; `borg-readonly` refuse `create`, `prune`, `compact`, `delete`…, `repo-create` jamais joué ; `borgmatic.timer` et `.service` masqués.
  - Preuve : `tofu/pangolin/storage_box.tf`, rôles `borgmatic`, `docker_drill` ; `systemctl is-enabled borgmatic.timer` donne `masked`.
- **Rapports vers la production (Uptime Kuma, ntfy, VictoriaLogs, Telegram, Beszel, alertes)**
  - Garde : `terraform_outputs = {}` (toutes les URL push, tous les clients OIDC, toutes les clés IA tombent à vide) ; rôles de rapport exclus ; `karakeep-reread.timer` (rôle `karakeep`) pas installé en `drill_mode`, jetons ntfy de Popote et de Fraîcheur vides, compte Tapo de Fraîcheur aussi ; `00-setup.yaml` (`ssh_login_notify`, `canary`) ne tourne pas sur le groupe `drill`.
  - Preuve : [README du rôle](../../ansible/roles/docker_drill/README.md), table par rôle.
- **Jetons qui tournent à l'usage (Withings de HealthLog)**
  - Garde : HealthLog exclu.
  - Preuve : idem.
- **Courrier et IMAP avec les vrais identifiants**
  - Garde : pare-feu Hetzner : sortie en liste blanche (DNS, NTP, 80, 443, 23), ni 25/465/587/2525, ni IMAP, ni SSH.
  - Preuve : `tofu test` de `tofu/pangolin` (`drill_is_isolated_from_production`).
- **Le serveur est pris pour Pangolin ou flip**
  - Garde : label `role=drill` : groupe Ansible `drill` seul (ni `hetzner`, ni `pangolin`, ni `flip`), aucun réseau privé, aucun NAT.
  - Preuve : `tofu test`, `.github/scripts/test_hetzner_inventory.py`.
- **Ports publiés par Docker (beszel 8090, vmauth 9428)**
  - Garde : pare-feu Hetzner : seul tcp/22, depuis l'IP du poste en /32 ; IPv6 coupée ; ces rôles ne sont de toute façon pas joués.
  - Preuve : `tofu test`.
- **Clé d'hôte SSH**
  - Garde : Tofu génère l'ed25519 et l'injecte par cloud-init ; la ligne `known_hosts` vient du state (`ansible/known_hosts.drill`, hors dépôt) ; `StrictHostKeyChecking=yes` ; aucun `ssh-keyscan`.
  - Preuve : `drill.tf`, `hetzner.py`.
- **Un `docker.yml` lancé sans y penser**
  - Garde : `hosts: "{{ drill_target | default('docker') }}"` : sans `-e drill_target=drill`, la production ; et un `assert` refuse l'hôte dont le groupe `drill` et `drill_mode` ne vont pas ensemble.
  - Preuve : `docker.yml`.
- **Un merge qui déploie pendant l'exercice**
  - Garde : rien du dépôt n'est modifié par l'exercice ; mais **un merge sur `main` déploie la production** comme d'habitude : ne pas fusionner de PR touchant les rôles pendant l'exercice (comme dans perte-totale-maison).
  - Preuve : `docs/conventions/ci.md`.

**Ne jamais lancer `backup.yaml` pour la copie** : elle autoriserait une clé de la
copie chez un sous-compte de production, en écriture. La copie n'a pas de clé
propre ; elle utilise celle de `restore-test`.

Les applis qui, restaurées, agiraient d'elles-mêmes sur HTTPS (flux RSS de
FreshRSS, robots de Karakeep, `webhooks` enregistrés dans une base) tournent
avec les données de la production : rien ne les en empêche à part le temps (quelques
heures) et l'absence d'identifiants de production dans leur environnement (OIDC,
URL push, clés IA vides). Un webhook HTTPS déjà enregistré dans une base partirait :
à relire dans l'appli avant de laisser tourner longtemps.

## Coût

Serveur `cx53` par défaut (16 vCPU, 32 Gio, 320 Go ; la VM de production a 3
cœurs, 12 Gio et 190 Gio dont ~105 Gio écrits : le `cx43`, 160 Go, serait trop
juste avec les images Docker) à Falkenstein (`fsn1`, le datacenter de la Storage Box). Prix
horaire : 0,06 € TTC d'après l'API Hetzner, qui le disait non commandable le
25/12/2026, à `fsn1` comme ailleurs en Europe (repli ci-dessous). Une IPv4 publique à 0,50 €/mois au prorata.
Aucun volume, aucune sauvegarde Hetzner.

Le `cx53` peut être indisponible à fsn1 (`resource_unavailable` à l'`apply`,
pare-feu et clé déjà créés). Les types disponibles se lisent dans
`GET /v1/server_types` (champ `locations[].available` ; l'ancien
`/v1/datacenters` est retiré). Un `cpx42` (8 vCPU AMD, 16 Gio, 320 Go, 0,13 €/h
TTC) a suffi : passer `server_type="cpx42"` dans le `-var drill` ; la
restauration ne monte jamais au-dessus du disque et du réseau.

## Diagnostic : prérequis

L'étage 1 de [perte-totale-maison.md](perte-totale-maison.md) est passé : poste,
clé age, SOPS, `HCLOUD_TOKEN` et clés du state dans l'environnement de `mise`,
`git submodule update --init`, `mise run init-pangolin`. Pour l'exercice, un poste normal
suffit. Une session où `sops` et `tofu -chdir=tofu/pangolin output` répondent.

## Réparation : la procédure

Chaque étape porte un repère (T0…). Démarrer le chronomètre à T0.

**T0. Créer le serveur** (depuis un clone à jour de `main`, hors checkout principal) :

```bash
ip=$(curl -4 -s https://ifconfig.me)   # -4 : le pare-feu attend une IPv4 en /32
mise exec -- tofu -chdir=tofu/pangolin plan  -var "drill={enabled=true,allowed_ssh_cidrs=[\"$ip/32\"]}"
```

Le plan ne doit montrer **que** la création de `tls_private_key.drill_host[0]`,
`hcloud_firewall.drill[0]` et `hcloud_server.drill[0]`, rien d'autre (sinon le
state a dérivé : s'arrêter). Puis, même `-var`, `apply`. Sylvain applique.

**T1. Clé d'hôte et accès.** La ligne `known_hosts` se lit dans le state, pas sur
le réseau ; la clé de borg va dans un fichier privé, jamais affichée :

```bash
mise exec -- tofu -chdir=tofu/pangolin output -raw drill_known_hosts_line > ansible/known_hosts.drill
( umask 077; mise exec -- tofu -chdir=tofu/pangolin output -raw storage_box_restore_test_ssh_private_key > "$XDG_RUNTIME_DIR/drill_borg_key" )
cd ansible
ansible-galaxy install --no-deps -r requirements.yml   # worktree neuf : sans, « role geerlingguy.docker was not found »
ansible-inventory --graph            # docker-drill sous @drill, et nulle part ailleurs ; si l'inventaire ne charge pas : mise exec -- tofu -chdir=tofu/proxmox init
ansible drill -m ping
```

**T2. Base : Docker, durcissement, borgmatic en lecture seule, outils.**

```bash
ansible-playbook docker.yml -e drill_target=drill -e docker_drill_key_file="$XDG_RUNTIME_DIR/drill_borg_key" --tags setup
```

Contrôle sur la copie : `systemctl is-enabled borgmatic.timer` donne `masked`.

**T3. Toutes les applis, à vide** (compose, `.env`, unités `dc@`, configurations
borgmatic ; les images se tirent ici : c'est le temps de téléchargement, mesuré
à part) :

```bash
ansible-playbook docker.yml -e drill_target=drill -e docker_drill_key_file="$XDG_RUNTIME_DIR/drill_borg_key"
```

(Grocy est en pause depuis décembre 2026 : tant qu'il l'est, `drill-check` le
saute et ce contrôle est sans objet.) Puis `sudo drill-check grocy` sur la copie : la sonde HTTP doit passer (elle
fait naître la base de Grocy, créée au premier appel de `/`, pas de
`/robots.txt` ni de `/login` ; l'enchaînement entier est à confirmer au
prochain exercice) ; le contrôle de la table `users` ne dit rien à ce stade
(base vide). Toute appli dont la base SQLite naît à la première requête
demande un appel HTTP avant le second passage. Et **une seconde fois, même commande avec `--tags app`**, une fois les
applis démarrées : Ansible ne repère une base SQLite (à exclure, à copier avant
sauvegarde) que sur le disque ; au premier passage elle n'existe pas encore, et
la configuration de l'appli ne la liste pas. Sans ce second passage,
`drill-restore-app` s'arrête sur ce constat plutôt que de relancer l'appli à vide.

**T4. Restaurer chaque appli**, sur la copie (`ssh sylvain@<drill_ipv4>`, en root).
Étage 1 d'abord (Nextcloud, Dawarich, Papra), puis le reste ; la durée de chaque
appli est dans sa ligne `RESTORE-RESULT` :

```bash
for app in nextcloud dawarich papra; do sudo drill-restore-app "$app"; done
for f in /etc/borgmatic.d/*.yaml; do
  a=$(basename "$f" .yaml)
  case "$a" in nextcloud|dawarich|papra) continue ;; esac   # déjà faites
  sudo drill-restore-app "$a"
done
```

`drill-restore-app` ne fait que lire Borg : si le fichier de configuration ne
passe pas par `borg-readonly`, il s'arrête. Il remet les copies SQLite avec
leur propriétaire et leur mode WAL, rejoue les dumps PostgreSQL et MariaDB, puis
relance l'appli. Une appli déployée depuis moins d'un jour n'a pas encore d'archive Borg : rien à restaurer, base vide, c'est attendu. Un échec s'arrête sur la première erreur : lire le message,
corriger, relancer l'appli seule (l'extraction repart de zéro).

**T5. Reconvergence** : les compose et `.env` extraits sont ceux de production ;
rejouer Ansible remet ceux du dépôt, et garantit que rien n'a changé :

```bash
ansible-playbook docker.yml -e drill_target=drill -e docker_drill_key_file="$XDG_RUNTIME_DIR/drill_borg_key" --tags app
```

**T6. Contrôles** : `sudo drill-check` (tableau « Vérification » plus bas), puis,
à l'œil sur trois applis au moins (Nextcloud, Papra, Dawarich), par un tunnel :
`ssh -L 18080:$(ssh sylvain@<ip> docker inspect -f '{{(index .NetworkSettings.Networks "newt").IPAddress}}' papra):1221 sylvain@<ip>`
puis `http://127.0.0.1:18080`. Le SSO de la production n'existe pas ici : la
connexion locale de l'appli, avec le compte du foyer, suffit pour voir ses données.

**T7. Détruire** (voir plus bas).

Noter hh:mm et la durée de chaque repère pendant l'exercice.

## Vérification : applis de la VM docker

`drill-check` fait les deux premières colonnes de chaque ligne (sonde HTTP sur
l'IP du conteneur, sans suivre de redirection, 200 à 399 ; tables non vides, comme
le test de restauration de la CI). Les applis sans dépôt Borg (`bentopdf`,
`enclosed`, `pairdrop`) n'ont que la sonde.

| Appli (dépôt) | Bases | Sonde (conteneur:port chemin) | Preuve des données |
|---|---|---|---|
| ardoise | sqlite | `ardoise:8080/status.php` | `ardoise.db` : `projects`, `bills` |
| beszel | sqlite | exclu (rôle non joué) | non vérifié sur la copie : le test de la CI le fait |
| betisier | mysql | `betisier:80/` | `betisier` : `personne`, `citation` |
| dawarich | postgresql | `dawarich-app:3000/api/v1/health` | `dawarich` : `users`, `points` |
| fraicheur | sqlite | `fraicheur:8080/sante` | `fraicheur.db` : `batiment`, `mesure` |
| grocy | sqlite | `grocy:80/` (302) | `grocy.db` : `users` |
| healthlog | postgresql | exclu (jetons Withings) | non vérifié sur la copie : test de la CI et restauration d'essai de [healthlog.md](healthlog.md) |
| homebox | sqlite | `homebox:7745/api/v1/status` | `homebox.db` : `users`, `groups` |
| karakeep | sqlite | `karakeep:3000/api/health` | `db.db` : `user`, `bookmarks` |
| monica_crm | mysql | `monica_crm:80/up` | `monica` : `users`, `accounts` |
| nextcloud | mysql | `nextcloud:80/status.php` | `nextcloud` : `oc_appconfig`, `oc_storages`, `oc_filecache` ; à l'œil : un fichier récent s'ouvre |
| openwebui | sqlite | `openwebui:8080/health` | `webui.db` : `user`, `auth` |
| papra | sqlite | `papra:1221/api/health` | `db.sqlite` : `users`, `documents` ; à l'œil : un document s'ouvre |
| popote | aucune (fichier) | `popote:8080/healthz` | `opt/apps/popote/data/popote.json` |
| rss | sqlite | `rss:80/api/` | `db.sqlite` : `category`, `feed` |
| speedtest_tracker | sqlite | `speedtest-tracker:80/api/healthcheck` | `database.sqlite` : `users`, `results` |
| trek | sqlite | `trek:3000/api/health` | `travel.db` : `users`, `trips` |
| wiki | mysql | `bookstack:80/login` | `bookstack` : `users` |
| wishlist | sqlite | `wishlist:3280/favicon.ico` | `prod.db` : `user` |
| yamtrack | sqlite | `yamtrack:8000/health/` | `db.sqlite3` : `users_user` |

`beszel`, `healthlog`, `victoria_logs`, `homepage` ne sont pas rejoués : voir le
[README du rôle `docker_drill`](../../ansible/roles/docker_drill/README.md).
Observation : la table de `drill-check.py` et `apps.json` sont gardées alignées
par un test de la CI (`test_drill_check.py`).

Connus pour gêner le contrôle : `betisier` se réinitialise chaque jour
(`betisier-reset.timer`) : lancer `drill-check betisier` juste après sa restauration ;
les SQLite des applis qui font un VACUUM au démarrage peuvent changer de taille.

## Destruction (fait partie de la procédure)

```bash
shred -u "$XDG_RUNTIME_DIR/drill_borg_key"; rm -f ansible/known_hosts.drill
mise exec -- tofu -chdir=tofu/pangolin plan      # sans -var drill
```

Le plan ne doit montrer **que** la destruction des trois ressources du T0
(serveur, pare-feu, clé TLS) ; puis `apply`. Vérifier, deux fois :

- `tofu -chdir=tofu/pangolin output drill_ipv4` donne `null` ;
- la console Hetzner (ou `GET /v1/servers?label_selector=role=drill` de l'API)
  ne liste **ni serveur, ni volume, ni pare-feu, ni snapshot** `role=drill`.

La clé privée de l'hôte de la copie vit chiffrée dans le state jusqu'à cette
étape, puis disparaît avec la ressource. Si l'`apply` échoue en route (serveur à
moitié détruit), recommencer ; ne pas laisser dormir un serveur chargé de données
personnelles. Lancer ensuite un `apply` ordinaire de `tofu/pangolin` reste
sans effet sur la production : `drill` éteint est son état par défaut.

## Sinistre réel : ce qui diffère (non préparé)

La copie est faite pour être jetée : sans Newt, sans sauvegarde, sans compte
Borg en écriture. La faire devenir la VM docker de production est une étape
**distincte, non rédigée ni testée**, à décider le jour venu (et à compléter ici
avec ce que l'exercice aura montré) :

1. Elle exige un inventaire où l'hôte s'appelle `docker` (`proxmox.py` lit le
   state de `tofu/proxmox`, qui n'existe plus : un fichier d'inventaire à la main
   avec `ansible/known_hosts.drill` comme `GlobalKnownHostsFile`).
2. Sortir du mode exercice : `drill_mode` faux, hôte hors du groupe `drill`, pare-feu
   Hetzner à rouvrir selon le besoin (les applis passent par Newt : seul SSH).
3. `docker.yml --tags setup`, puis `backup.yaml` (clé de root de la copie chez le
   sous-compte `backup-docker`, en écriture : les dépôts de production reprennent),
   puis le rôle `newt` (les identifiants du site `docker` : Pangolin route de
   nouveau vers la copie, sans changement de DNS).
4. Débloquer HealthLog, Beszel, Homepage, VictoriaLogs et les rapports (les
   rôles exclus de `docker.yml`).
5. Ne jamais allumer `newt` avec l'ancienne VM encore vivante.

## Prévention

- Rejouer l'exercice chaque année, recopier le total dans
  [matrice-des-donnees.md](../matrice-des-donnees.md) (ligne « VM docker entière »)
  et corriger [perte-totale-maison.md](perte-totale-maison.md) (étage 4 :
  durées réelles).
- Revoir la liste des rôles exclus et les « effets sortants » à chaque appli
  ajoutée à la VM docker (README de `docker_drill`).
- Garder `tofu test` de `tofu/pangolin` vert : il prouve le pare-feu et l'absence
  de réseau privé.
