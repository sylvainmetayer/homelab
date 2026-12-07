# Architecture du homelab

La carte à garder en tête quand quelque chose casse (en schémas :
[carte.md](carte.md)).

| Pour | Aller à |
|---|---|
| Le détail des conventions | [AGENTS.md](../AGENTS.md) (index) ; rôles : leur README.md ; transverses : [conventions/](conventions/ansible.md) |
| Une panne | [runbooks/](runbooks/README.md) |
| Le pourquoi d'un choix | [adr/](adr/README.md) |

## Le chemin d'une requête

```mermaid
flowchart LR
  user([Navigateur]) -- "HTTPS 443<br/>DNS OVH *.sylvain.cloud / *.sylvain.dev" --> traefik
  user -. "planning.sylvain.dev, docs.sylvain.cloud, ref.…<br/>(CNAME, hors Pangolin)" .-> cfpages["Cloudflare Pages<br/>sites statiques"]

  subgraph pangolin_vm["VM Pangolin (Hetzner, IP publique)"]
    direction TB
    traefik["Traefik<br/>certificats Let's Encrypt"]
    bouncer["bouncer CrowdSec (plugin Traefik)<br/>IP bannies : 403"]
    crowdsec["CrowdSec<br/>journal d'accès, AppSec (alertes)"]
    badger["Badger (plugin Traefik)<br/>redirections, règles pays/chemins, SSO"]
    pangolin_app["Pangolin<br/>config, SQLite, API"]
    gerbil["Gerbil<br/>WireGuard 51820/21820 UDP"]
    traefik --> bouncer --> badger --> pangolin_app
    bouncer -. "décisions (15 s), AppSec" .-> crowdsec
    traefik -. "même espace réseau<br/>(network_mode: service:gerbil)" .-> gerbil
  end

  gerbil == "tunnel WireGuard" ==> newt_docker
  gerbil == tunnel ==> newt_pi
  gerbil == tunnel ==> newt_flip
  gerbil == tunnel ==> newt_lxc
  gerbil == tunnel ==> newt_pc
  gerbil == tunnel ==> newt_demo

  subgraph home["Maison (réseau local)"]
    subgraph docker_vm["VM docker (Proxmox, id 100)"]
      newt_docker["newt (dc@newt)"] -- "réseau docker newt" --> app1["rss, nextcloud, …<br/>(dc@service)"]
    end
    subgraph pi["Raspberry Pi"]
      newt_pi[newt] --> immich["immich,<br/>immich-swipe (clé d'API côté serveur)"]
    end
    newt_lxc["LXC newt (Proxmox, id 200)<br/>site proxmox-lxc"] --> lan["ressources privées :<br/>docker-apps.internal, pi.internal,<br/>NAS, Proxmox"]
    subgraph pc["PC de Sylvain (Fedora, GNOME), POC support à distance"]
      newt_pc["newt (newt.service)<br/>site pc-sylvain"] -- "127.0.0.1:5901" --> relay_vnc["grd-vnc-relay<br/>(ouvre le TLS anonyme de GNOME)"]
      relay_vnc -- "127.0.0.1:5900" --> grd["GNOME Remote Desktop<br/>VNC de la session ouverte"]
    end
    subgraph nas["NAS Ugreen (192.168.1.137)"]
      newt_nas["newt (dc@newt)<br/>site nas"] -- "réseau docker newt, 443 et 8443" --> traefik_nas["nas-proxy (dc@nas_proxy)<br/>media. et nas.sylvain.cloud, privés"]
      relay_nas["nas-proxy-443 (dc@nas_proxy)<br/>443 de l'hôte, réseau hôte"] -- "TCP + PROXY v2, 8444" --> traefik_nas
      traefik_nas -- "réseau privé media" --> jellyfin[jellyfin]
      traefik_nas -- "IP LAN, 9999" --> ugos[interface d'UGOS]
      traefik_nas -- "réseau mediamanager_proxy" --> mediamanager["mediamanager (à l'essai)<br/>qBittorrent, Prowlarr derrière gluetun"]
    end
  end

  subgraph netcup["VPS netcup demo-planning (IP dans SOPS)"]
    newt_demo[newt] --> demo["démo Flip Planning (publique),<br/>Guestroll"]
  end

  subgraph hetzner_priv["Hetzner, réseau privé 10.0.0.0/16"]
    subgraph flip["flip (10.0.1.10, sans IP publique)"]
      newt_flip[newt] --> fp["flip_planning (prod),<br/>promptoramix, openpost"]
    end
  end
```

1. Le DNS (`tofu/dns`, chez OVH) envoie tous les sous-domaines vers l'IP
   publique de Pangolin.
2. **Traefik** termine le TLS (certificats Let's Encrypt dans
   `/opt/pangolin/config/letsencrypt`). Le **bouncer CrowdSec** répond 403 aux
   IP bannies (scénarios sur le journal d'accès, liste communautaire ;
   jamais la maison : [runbooks/crowdsec.md](runbooks/crowdsec.md)), puis
   Traefik passe la requête à **Badger**, le
   middleware de Pangolin, qui applique les règles de la ressource : chemins
   publics (priorités 1 à 9), pays FR et DE autorisés (10, 11), pays de voyage
   (20), tout le reste refusé (99). Ensuite seulement vient le SSO. Ce qui
   passe sans lui (applis mobiles, flux, liens de partage, MCP), appli par
   appli : [acces-mobile.md](acces-mobile.md).
3. **Gerbil** porte les tunnels WireGuard. Chaque hôte fait tourner un
   **Newt** qui ouvre un tunnel *sortant* vers Pangolin : aucun port entrant
   n'est ouvert à la maison ni sur flip.
4. Newt joint le conteneur par son nom sur le réseau Docker `newt`. Un
   conteneur qui n'est pas sur ce réseau est injoignable, même s'il tourne.
5. Si toutes les cibles d'une ressource sont en échec de healthcheck, Pangolin
   sert sa **page de maintenance** (réponse 200). Le moniteur Uptime Kuma
   cherche le titre de cette page (mot-clé inversé) : le trouver = DOWN
   (`tofu/pangolin_config/maintenance.tf`).

Tout ce routage (ressources, cibles, règles, rôles SSO, moniteurs Uptime
Kuma) est déclaré dans `tofu/pangolin_config/`, une entrée de
`local.websites` par appli (`website_<app>.tf`). Aucun label Docker.

Quelques ressources s'écartent du modèle « SSO partout », chacune relue dans
son `website_<app>.tf` :

- **`pwpush.sylvain.cloud`** (Enclosed, VM docker) : notes chiffrées à
  usage unique pour remettre un jeton renouvelé ; la lecture d'une note
  (`local.enclosed_read_paths`) est ouverte sans SSO de tout pays, la
  création reste derrière le SSO. La clé ne quitte jamais le fragment du lien.
- **`sante.sylvain.cloud`** (HealthLog, VM docker) : seules les
  notifications Withings (`/api/withings/webhook/<secret>`, un segment, sans
  filtre pays : Withings appelle de ses serveurs) passent sans SSO.
- **`swipe-photos.sylvain.cloud`** (Immich Swipe, Pi) : son nginx passe
  `/api/` à Immich en y posant la clé d'API de Sylvain, jamais envoyée au
  navigateur ; d'où un rôle Pangolin à lui, `immich-swipe`, distinct de celui
  d'Immich ([README d'immich](../ansible/roles/immich/README.md)).

Les **redirections de domaine** sont aussi faites par Pangolin
(`pangolin_redirect`, `tofu/pangolin_config/redirects.tf`, Pangolin 1.25 et
Badger v1.8.0) : `sylvain.dev` vers `https://www.sylvain.dev` (permanente,
chemin conservé) et `memoire.epsi.sylvainmetayer.fr` vers le PDF du mémoire
(temporaire). Elles passent avant toute ressource et avant le SSO, sans
règles de pays. Seul reste dans Traefik le service worker de retrait de
`sylvain.dev` (`pangolin_service_worker_retirements`, à retirer après le
04/01/2027), en priorité 3000, au-dessus de la bande 1001-2000 des
redirections de Pangolin.

**Support à distance** (POC du 08/11/2026) : prendre la main sur un PC depuis
un navigateur, par une ressource Pangolin publique en mode `vnc` (client web
servi par Pangolin, pont fait par le Newt du site), derrière le SSO, le rôle
`support` et les règles FR/DE (`tofu/pangolin_config/remote_support.tf`).
Le PC n'ouvre aucun port : son Newt vise la boucle locale. Sur le poste de
Sylvain (`ansible/pc-support.yml`), GNOME Remote Desktop n'offre que le TLS
anonyme, que le client du navigateur ne négocie pas : un relais local
(`grd-vnc-relay`) l'ouvre à sa place. Le RDP du navigateur est refusé par
GNOME (pas de pipeline graphique). Ces sites ne sont pas dans l'alerte
« Site hors ligne ». Mise en place et démontage :
[runbooks/support-a-distance.md](runbooks/support-a-distance.md) ; PC de la
famille (Debian, Windows), à la main :
[runbooks/support-a-distance-famille.md](runbooks/support-a-distance-famille.md).

Hors Pangolin : `planning.sylvain.dev` (la page produit de Planning Équipes,
`tofu/planning`), comme `tofu/ref`, `tofu/site`, `tofu/1y` et `tofu/docs`
(`docs.sylvain.cloud`, ce dossier `docs/` : [site README](../docs-site/README.md)),
est servi par Cloudflare Pages ; son CNAME prime sur le joker
`*.sylvain.dev` (ou `*.sylvain.cloud`).

Une exception, Jellyfin sur le NAS, qui n'est pas public : une seule adresse,
`https://media.sylvain.cloud`, sans rien exposer sur Internet. Le A public
`media.sylvain.cloud` (`tofu/dns/media.tf`) vise l'IP **LAN** du NAS et prime
sur le joker `*.sylvain.cloud`. Un Traefik propre au NAS (`nas-proxy`, rôle
`nas_proxy`, unité `dc@nas_proxy`) termine le TLS avec un certificat Let's
Encrypt obtenu par DNS-01 OVH, puis passe à Jellyfin. Il sert de même
l'interface d'UGOS : `https://nas.sylvain.cloud` (A public vers l'IP LAN
du NAS, `tofu/dns/nas.tf`), à la maison comme avec le client Pangolin
(ressource privée `nas.sylvain.cloud` du site `proxmox-lxc`, qui vise l'IP LAN
du NAS en TCP 22, 443, 445, 8443 et 9999). Secours : `http://192.168.1.137:9999`.
Et MediaManager, à l'essai (on demande un film, Prowlarr cherche, qBittorrent
télécharge, tous deux dans le réseau de `gluetun`, tunnel WireGuard avec
coupe-circuit, dans son propre dossier de `media`, lu par deux bibliothèques Jellyfin à part :
[README du rôle](../ansible/roles/mediamanager/README.md)), exactement comme Jellyfin :
`https://mediamanager.sylvain.cloud` (A public vers l'IP LAN du NAS,
`tofu/dns/mediamanager.tf`), ressource privée du même nom sur le site `nas`
(rôle `mediamanager`), qui vise `nas-proxy` en TCP 443 et 8443 ; Traefik
joint MediaManager par le réseau Docker `mediamanager_proxy`. Prowlarr et qBittorrent (`prowlarr.sylvain.cloud`, `qbittorrent.sylvain.cloud`) suivent le même chemin, par gluetun, pour le seul rôle `mediamanager-admin`.
L'Uptime Kuma de PikaPods ne joint pas ces cinq noms : le NAS vérifie
lui-même chaque matin l'échéance de leurs certificats
(`nas-proxy-cert-check.timer`) et pousse le résultat au moniteur
« Certificats NAS », rouge sous 14 jours restants ou sans nouvelles depuis
deux jours ; et toutes les 5 minutes la santé de Jellyfin et de MediaManager
par ce même Traefik (`nas-health-check.timer`), poussée à un seul moniteur,
« Healthcheck NAS » (le message nomme l'appli en échec).

- En LAN : `https://media.sylvain.cloud`, sans port, ou en `:8443`. Repli :
  `http://192.168.1.137:8096`.
- Dehors, avec le client Pangolin (rôle `jellyfin`) : les mêmes adresses. La
  ressource privée du même nom (alias) vise Traefik sur le réseau `newt`, en
  TCP 443 et 8443 : une appli réglée à la maison n'a pas à changer d'adresse.

Deux ports, parce que le 443 du NAS n'est à nous que tant que l'interface
d'UGOS ne le reprend pas. Le 8443 est publié par Docker sur `nas-proxy` et ne
dépend de rien d'autre. Le 443 de l'hôte n'est libre que si la redirection
HTTPS de l'interface d'UGOS est décochée (sinon son nginx y répond par un 307
vers `:9443`) ; il est tenu par un relais, `nas-proxy-443`, second service du
même compose : un Traefik en réseau hôte qui passe chaque connexion TCP telle
quelle à `nas-proxy` (entrée non publiée `8444`, en PROXY protocol v2 pour
garder l'IP du client). Si une mise à jour d'UGOS recoche la redirection,
nginx prend le 443 au boot, le relais sort et Docker le relance chaque minute,
mais `nas-proxy` et le 8443 tournent : un 443 publié par Docker sur
`nas-proxy` aurait au contraire empêché tout le conteneur de démarrer. Le
déploiement (`--tags nas_proxy`) échoue alors en le disant. Rien ne garantit
pourtant que nginx démarre avant Docker : si le relais tient déjà le 443
quand nginx (re)démarre avec la case recochée, c'est nginx qui échoue, et
toute l'interface d'UGOS avec lui ; secours en SSH : `docker stop
nas-proxy-443`, redémarrer nginx, décocher la case, `docker start
nas-proxy-443`. Le port 80 reste au nginx d'UGOS (le DNS-01 n'en a pas
besoin).

Le mode d'emploi (applis, cast, dépôt et nommage des fichiers, causes de
transcodage, commande ffmpeg de la version 1080p) est dans [media.md](media.md).

## Le fournisseur d'identité, une exception

`id.sylvain.cloud` (Pocket ID, [ADR 0030](adr/0030-pocket-id-fournisseur-identite-pilote.md))
est la seule adresse publique qui ne passe ni par le mur SSO ni par le filtre
FR/DE : le Traefik de Pangolin la route directement vers le conteneur `pocket-id`
de la même VM (un routeur du fichier dynamique, pas une ressource), derrière la
limite de débit par IP, CrowdSec et les en-têtes de l'entrypoint. Sur le mur, un
login Pocket ID crée un utilisateur externe dont les rôles sont ceux de ses
groupes Pocket ID (un groupe par rôle d'appli) ; les comptes internes restent
gérés dans Pangolin. Procédure et secours :
[runbooks/pocket-id.md](runbooks/pocket-id.md).

## Où tourne quoi

| Hôte | Où | Créé par | Configuré par | Ce qui tourne |
|---|---|---|---|---|
| `pangolin` | Hetzner Cloud (nbg1), IP publique | `tofu/pangolin` | `ansible/pangolin.yaml` | pile Pangolin (`pangolin.service`, unité **système**, root), NAT du réseau privé (`nat-gateway.service`), ufw + fail2ban, CrowdSec (HTTPS), Pocket ID (`id.sylvain.cloud`, fournisseur d'identité, voir plus haut), ntfy (`ntfy.sylvain.cloud`, notifications, [ADR 0037](adr/0037-ntfy-sur-la-vm-pangolin.md)) |
| `flip` | Hetzner Cloud (fsn1), **sans IP publique** | `tofu/pangolin/flip.tf` | `ansible/flip.yml` | Flip Planning (prod), Promptoramix, OpenPost |
| `docker` | VM Proxmox 100 (3 cœurs, 12 Gio, sur le SSD M.2 SATA de l'hôte) | `tofu/proxmox` | `ansible/docker.yml` | toutes les autres applis |
| `pi` | Raspberry Pi, réseau local | à la main | `ansible/pi.yml` | Immich (avec Immich Swipe, Kiosk, Power Tools et Selfie Timelapse), Blocky (DNS, conteneur) ; gardé hors de Proxmox pour isoler Immich ([ADR 0020](adr/0020-garder-le-raspberry-pi-pour-immich.md)) |
| `demo-planning` | VPS netcup (VPS Lite 1), commandé dans la console netcup, hôte statique de l'inventaire (IP dans SOPS : `demo_planning_ansible_host`), SSH ouvert à Pangolin seul | à la main | `ansible/demo-planning.yml`, à la main seulement | démo publique de Flip Planning ([ADR 0038](adr/0038-demo-planning-publique.md)), Guestroll ([ADR 0039](adr/0039-guestroll-sur-demo-planning.md)), Newt du site `demo-planning`, borgmatic (sous-compte `demo-planning`), agents Beszel et de journaux |
| LXC newt | conteneur Proxmox 200 | `tofu/proxmox` | `ansible/lxc.yml`, à la main seulement (rôles `security`, `newt_service`, `beszel_agent`, `log_agent`, `update_notify` et `blocky`, identifiants lus dans l'état `pangolin_config`) | le Newt du site `proxmox-lxc` : ressources privées du réseau local ; Blocky (DNS, binaire) |
| NAS | Ugreen (UGOS Pro), réseau local, 192.168.1.137 | à la main | `ansible/nas.yml`, à la main seulement | exports NFS, Jellyfin, apprentissage automatique d'Immich (`immich_ml`), Traefik du NAS (`nas_proxy`), Newt du site `nas`, copie de kDrive, MediaManager (à l'essai), borgmatic en conteneur ; stockage des sauvegardes vzdump |
| `pve` | hôte Proxmox VE, réseau local | à la main | `ansible/pve.yml`, à la main seulement | la VM docker et le LXC newt ; agent Beszel, agent de journaux, alerte de connexion SSH, test de restauration vzdump, avis de mises à jour, durcissement (rôle `pve_hardening` : SSH par clé seule, pare-feu PVE de l'hôte en DROP sauf le LAN sur 22 et 8006, dépôt sans abonnement, zone SDN inutile retirée ; secours : [runbook](runbooks/proxmox-injoignable-apres-durcissement.md)) |
| PC de Sylvain | poste Fedora, réseau local | à la main | `ansible/pc-support.yml`, à la main seulement (localhost, `-K`) | POC support à distance : Newt du site `pc-sylvain` (`newt.service`, au boot), GNOME Remote Desktop (VNC de la session, RDP de GDM), relais `grd-vnc-relay` (service utilisateur), règles firewalld qui gardent 5900 et 3389 hors du LAN |
| Storage Box | Hetzner | `tofu/pangolin` | `ansible/backup.yaml` | dépôts Borg |
| Cloudflare Pages | Cloudflare | `tofu/planning`, `tofu/ref`, `tofu/site`, `tofu/1y`, `tofu/docs` | le dépôt de chaque site | sites statiques (`planning.sylvain.dev`, `docs.sylvain.cloud`…), hors Pangolin |

Sur les hôtes à applis (`docker`, `pi`, `flip`), chaque appli est un projet
Compose dans `/opt/apps/<service>`, lancé par l'unité systemd **utilisateur**
`dc@<service>` de `sylvain` (modèle `ansible/roles/docker_service`). Newt
lui-même est `dc@newt`. Sur le NAS, le même modèle tourne en unité
**système**, root, sous `/volume1/docker/<service>`.

**flip** n'a pas d'IP publique (choix assumé, Pangolin en point unique :
[ADR 0019](adr/0019-flip-sans-ipv4-publique.md)) :

- il sort sur Internet par Pangolin : route `0.0.0.0/0` du réseau privé vers
  Pangolin (`hcloud_network_route.nat`, `tofu/pangolin/nat.tf`), MASQUERADE
  posé par `nat-gateway.service` (rôle `nat_gateway`), route par défaut et DNS
  maintenus côté flip par `nat-client-watchdog` (rôle `nat_client`) ;
- on s'y connecte en SSH par rebond sur Pangolin (`mise run ssh_flip` dans
  `ansible/`, ProxyCommand généré par `ansible/inventory/hetzner.py`) ;
- `flip.internal` (ressource privée Pangolin) passe par le Newt de flip
  lui-même : jamais pour Ansible, une play qui relance newt couperait sa
  propre connexion.

## Le DNS de la maison (Blocky)

Le DHCP de la Bbox doit annoncer deux résolveurs Blocky (rôle `blocky`,
[ADR 0012](adr/0012-filtrage-dns-blocky.md) ; au 11/11 la bascule n'est
pas faite, toujours prévue) : le LXC newt (192.168.1.200,
binaire, `lxc.yml`) et le Pi (192.168.1.96, conteneur publié sur son IP LAN
seule, `pi.yml`). Une panne de l'un passe inaperçue des clients, qui
basculent sur l'autre.

- **Amont** : DNS-over-TLS vers DNS4EU (sans filtre) et Mullvad (`parallel_best`), amorcé par
  leurs IP (`bootstrapDns`) : Blocky ne dépend ni du `resolv.conf` de son hôte
  ni de la Bbox. Cache et préchargement des noms fréquents.
- **Filtrage** : HaGeZi Pro (publicités, traqueurs) et HaGeZi TIF medium
  (domaines malveillants), téléchargées chaque jour, copie gardée sur disque ;
  réponse `0.0.0.0`. Exceptions : `blocky_allowlist`, par PR. Groupes par
  client possibles (`blocky_client_groups`), un seul aujourd'hui.
- **Noms locaux** : le domaine `lan` (noms du DHCP de la Bbox, `pi.lan`,
  `data.lan`…) et la zone inverse du LAN renvoyés à la Bbox ; `pve.lan`,
  `docker.lan`, `nas.lan`, `newt-lxc.lan` déclarés dans le rôle.
- **Rebinding** : une réponse publique qui pointe dans le LAN est vidée, sauf
  `media.sylvain.cloud`, `nas.sylvain.cloud` et `mediamanager.sylvain.cloud`
  (A de `tofu/dns` vers le NAS).
- **Aucun journal des requêtes.**
- **Supervision** : Uptime Kuma (PikaPods) ne joint pas le LAN ; chaque hôte
  vérifie son Blocky toutes les 5 minutes (`blocky-check.timer` : un nom qui
  résout, un nom bloqué) et pousse aux moniteurs « DNS Raspberry Pi » et
  « DNS LXC newt » (`tofu/pangolin_config/cron_dns.tf`), alertes sur
  Telegram et ntfy.
  La même unité écrit aussi les requêtes et blocages depuis son passage
  précédent (`blocky_stats.py`, lu sur le port HTTP local de Blocky, qui ne
  quitte jamais 127.0.0.1) : VictoriaLogs les reçoit par l'agent de
  journaux, la carte « Blocky » de Homepage en fait la somme sur 24 h.
- **Dehors** : le client Pangolin d'un téléphone peut envoyer son DNS dans le
  tunnel vers 192.168.1.200 (ressource privée `dns`), réglage à faire dans
  l'appli ([runbook](runbooks/dns-blocky.md)).

## D'où vient chaque secret

```mermaid
flowchart LR
  agekey["Clé age perso<br/>~/.config/sops/age/keys.txt"]
  root["secrets/secrets.sops.yaml<br/>jetons Hetzner, OVH, Cloudflare,<br/>Proxmox, S3, Uptime Kuma,<br/>passphrase des states"]
  ans["secrets/ansible.sops.yaml<br/>mots de passe des applis,<br/>passphrase Borg, sous-comptes,<br/>clés S3 de lecture du state"]
  agekey --> root
  agekey --> ans
  root -- "mise (_.file) : variables d'environnement et TF_VAR_*" --> tofu[OpenTofu]
  ans -- "community.sops.load_vars" --> ansible[Playbooks]
  ans -- "data sops_file (tofu/github)" --> gh["Secrets GitHub<br/>environnement production"]
  gh -- "SOPS_AGE_KEY, SSH_PRIVATE_KEY,<br/>OLM_ID/SECRET" --> ci[CI de déploiement]
  ci --> ansible
  tofu -- "states sur S3 OVH" --> s3[("homelab-tf-state-sylvain")]
  s3 -- "sorties de pangolin_config (tofu output) :<br/>URL push, identifiants Newt de flip" --> ansible
```

- **Où** : les deux fichiers SOPS et l'inventaire de rotation vivent dans le
  dépôt privé `homelab-secrets`, monté en sous-module à `secrets/`
  ([ADR 0018](adr/0018-secrets-depot-prive.md)) ; la CI le clone avec une
  clé de déploiement en lecture seule (`HOMELAB_SECRETS_SSH_KEY`).
- **Destinataires age** (`.sops.yaml`, post-quantiques `age1pq1…`) : `perso`
  `pro` et `secours` pour les deux fichiers ; `github-actions` pour `secrets/ansible.sops.yaml` seulement
  (la CI n'a pas les jetons cloud).
- **States OpenTofu** : tous dans le bucket S3 `homelab-tf-state-sylvain`
  (OVH, `s3.eu-west-par.io.cloud.ovh.net`), tous **chiffrés** (`encryption.tf`,
  AES-GCM, passphrase `TF_VAR_state_encryption_passphrase` de
  `secrets/secrets.sops.yaml`), avec un verrou natif (`use_lockfile`) : un seul
  plan ou apply à la fois par module
  ([opentofu.md](conventions/opentofu.md)).
  - `pangolin_config` a une passphrase dédiée
    (`TF_VAR_pangolin_config_state_passphrase`, migré le 12/11/2026) ; Ansible
    et la CI la lisent dans `secrets/ansible.sops.yaml`, clé
    `tofu_state_passphrase`.
  - Ansible lit les sorties de ce state par `tofu output` : un utilisateur S3
    dédié (`tofu/s3_state/user_ansible.tf`) n'a le droit que de lire cet
    objet. Pour cette raison il ne lit ni `data sops_file` ni le state de
    `tofu/pangolin` (une data source est écrite en entier dans le state) : ses
    secrets arrivent en variables `TF_VAR_*` que `mise.toml` tire des clés SOPS.
- **Ordre d'application** : `tofu/pangolin` d'abord (`pangolin_config` et
  `dns` lisent son state), puis `tofu/pangolin_config`, puis les playbooks.

## Ce que déploie la CI, et quand

| Workflow | Quand | Ce qu'il fait |
|---|---|---|
| `lint.yaml` | chaque PR | jobs `Ansible lint` (+ `check_sops_shadowing.py`), `OpenTofu lint`, `CI lint` (zizmor, actionlint, hadolint) ; le build de `docs-site/` (`npm run build` : un lien ou une ancre cassés de `docs/` échouent la PR) quand la PR touche `docs/` ou `docs-site/` |
| `test.yaml` | chaque PR (sélection), le lundi et à la main (tout) | un job par scénario Molecule et par module Tofu atteint par la PR (`select_tests.py` ; label `full-tests` : tout), récapitulés dans `Tests` |
| `codeql.yaml` | le lundi, à la main, PR et push sur `main` touchant `.github/scripts/**` | analyse CodeQL (`actions`, `python`) vers l'onglet Security ; la configuration par défaut de GitHub reste désactivée |
| `deploy-docker-app.yaml` | **push sur `main`** touchant `ansible/roles/**`, un des quatre playbooks (`docker.yml`, `pi.yml`, `pangolin.yaml`, `flip.yml`), `host_vars/<hôte>/`, `group_vars/all/**`, `ansible/tasks/**` ou `requirements.yml` ; à la main ; le `schedule` rattrape les runs annulés de nuit ([conventions/ci.md](conventions/ci.md)) | déduit les tags des rôles modifiés (`resolve_docker_tags.py`), monte le tunnel OLM, lance le(s) playbook(s) sur les vrais hôtes |

- **`docs/**` et `docs-site/**` ne déploient rien sur un hôte** : Cloudflare
  Pages construit chaque push qui les touche (`main` en production, un aperçu
  par branche), sans passer par `deploy-docker-app.yaml`
  ([docs-site/README.md](../docs-site/README.md)).
- **Merger = déployer.** Le ruleset `main` (`tofu/github/ruleset_homelab.tf`)
  exige une PR et les checks `Ansible lint`, `OpenTofu lint`, `Tests` et
  `CI lint` ; le rôle admin peut contourner (correctif urgent).
- Les secrets du déploiement sont dans l'environnement GitHub `production`,
  lisible depuis `main` seulement (`tofu/github/environments.tf`).
- La CI ne lance **jamais** `tofu apply` : l'infra et le routage Pangolin
  s'appliquent à la main.
- **Renovate** ([conventions/ci.md](conventions/ci.md)) : épingle les images
  par digest, ne propose une version tierce que 3 jours après sa publication
  (`minimumReleaseAge`), ne rebase une PR que si elle est en conflit. Toute
  montée majeure (hors nos images) attend une case cochée sur le Dependency
  Dashboard, l'issue #5 (la MariaDB officielle de Nextcloud n'en voit aucune :
  elle reste sur la LTS 12.3, et son Redis `-bookworm` sur la 8.2). Les digests
  et les correctifs arrivent groupés le lundi avant 9 h, en deux PR :
  - « weekly stateless automerged updates » **fusionne seule** (auto-merge
    GitHub, une fois les quatre checks du ruleset verts, donc déployée dans la
    foulée) : les images sans base ni migration de données, sur liste blanche
    (`homepage`, `karakeep-chrome`, `nginx-unprivileged`, et `debian`, la base
    de l'image Molecule), hors du rôle `flip_planning` (le redémarrage
    emporterait le planning de production et sa base), et les correctifs des
    GitHub Actions (`uses:` ; jamais un digest seul, signe d'un tag déplacé).
    `rclone` n'y est pas : son rôle (`kdrive_sync`) est sur le NAS, que le merge
    ne déploie pas ;
  - « weekly digest and patch updates », tout le reste, à fusionner à la main.

  Les mineures arrivent dans la même fenêtre, une PR par paquet (pas de
  groupe : la migration de données de chaque appli se lit et se déploie à
  part), à la main (les groupes nommés, `beszel`,
  `pangolin-role-dependencies`…, gardent leur PR, le lundi aussi).
  Fusionnent seuls, sans délai ni fenêtre du lundi : les digests de
  `promptoramix`. Les versions de `planning-equipes` ne sont plus fusionnées
  seules depuis le 30/11/2026 : chacune attend un merge à la main, qui la
  déploie en production. Le chemin rapide d'un correctif de sécurité d'image
  n'est pas Renovate : l'alerte CRITICAL du lundi de `trivy.yaml`, puis un bump
  à la main. Rien de ce qui touche `path_bypass_images.json` ne fusionne seul :
  la note de la PR demande de relire les sources listées dans `reread` avant le
  merge à la main.

## Les sauvegardes

```mermaid
flowchart LR
  subgraph host["Chaque hôte (docker, pi, pangolin, flip, nas, pve, demo-planning)"]
    timer["borgmatic.timer<br/>01:00"] --> bm["borgmatic (root)<br/>/etc/borgmatic.d/app.yaml"]
    bm -- "dump dans le conteneur" --> db[("Postgres / MariaDB")]
    bm -- "sqlite3 VACUUM INTO / .backup" --> sq["/var/lib/borgmatic-sqlite/app"]
  end
  bm -- "borg sur SSH, port 23<br/>clé /root/.ssh/borgmatic_storage_box_ed25519" --> sub["Sous-compte backup-hôte<br/>voit seulement backup/hôte/"]
  sub --> box[("Storage Box<br/>9 snapshots quotidiens")]
  bm -- "push après succès" --> kuma[Uptime Kuma]
```

- **Un dépôt Borg par appli**, chiffré (`repokey-blake2`, passphrase
  `backup_passphrase`), dans le dossier de son hôte : `backup/<hôte>/<app>`.
- **Un sous-compte Storage Box par hôte** (`tofu/pangolin/storage_box_subaccounts.tf`) :
  root compromis sur un hôte ne voit pas les dépôts des autres. La clé de root
  est générée sur l'hôte (rôle `borgmatic`) et autorisée chez son sous-compte
  par `ansible/backup.yaml`.
- **Snapshots** de la Storage Box (`tofu/pangolin/storage_box.tf`) : 9
  automatiques, qu'aucun sous-compte ne peut effacer. C'est le filet si un
  hôte compromis efface ses dépôts. Ils disparaîtraient avec la box : elle
  porte `delete_protection` (l'API refuse sa suppression tant que la
  protection n'est pas levée) en plus du `prevent_destroy` de tofu.
- **Pangolin** a en plus les sauvegardes Hetzner de sa VM (`backups = true`,
  7 images quotidiennes) : la reprise rapide, même IP et même clé d'hôte
  ([runbooks/reconstruction-pangolin.md](runbooks/reconstruction-pangolin.md)).
  Elles restent chez Hetzner et partent avec le serveur : Borg reste la copie
  de référence.
- Rétention Borg : 7 quotidiennes, 4 hebdomadaires, 6 mensuelles, 1 annuelle.
- Un modèle unique, `ansible/roles/borgmatic/templates/app.yaml.j2`, appelé
  par chaque rôle via `include_role: borgmatic tasks_from=app.yml`.
- **Le NAS** (Jellyfin et MediaManager : configuration, base SQLite de Jellyfin et dump PostgreSQL de MediaManager, jamais les médias,
  qui n'ont que les instantanés d'UGOS) : rien ne s'installe sous UGOS,
  borgmatic y tourne dans son image officielle (`borgmatic_install:
  container`, `host_vars/nas`). `borgmatic.timer` (02:30) lance
  `docker compose run --rm` par l'enrobage `/volume1/docker/borgmatic/borgmatic`,
  configurations et clé sous `/volume1/docker/borgmatic`, montées au même
  chemin dans le conteneur ; même modèle, même dépôt par appli, sous-compte
  `backup-nas`.
- **L'hôte Proxmox** sauvegarde en plus la VM docker et le LXC newt entiers
  (job vzdump de `tofu/proxmox/backup.tf`, 21:00, sur le NFS du NAS). Le 2 et
  le 16 du mois, `vzdump-restore-test.timer` (rôle `vzdump_restore_test`,
  `pve.yml`) restaure le LXC sur un id jetable, sans réseau, le démarre puis
  le détruit, et vérifie l'archive entière de la VM ; résultat sur ntfy et au
  moniteur « Test restauration vzdump » ; chaque matin,
  `vzdump-freshness.timer` vérifie que l'archive de la nuit existe et pousse
  au moniteur « Sauvegarde vzdump » (26 h), seule alerte d'un job en échec :
  [runbooks/test-restauration-vm.md](runbooks/test-restauration-vm.md).
- Restauration : [runbooks/sauvegarde-et-restauration.md](runbooks/sauvegarde-et-restauration.md)
  et [backup-restore.md](backup-restore.md).

## La supervision (Beszel)

Uptime Kuma dit si une appli répond et si ses sauvegardes passent ; Beszel
dit comment vont les hôtes : CPU, mémoire, disques, réseau, conteneurs, et
S.M.A.R.T. là où il y a des disques physiques. Un hub (rôle `beszel`, VM
docker, `monitoring.sylvain.cloud` derrière le SSO puis le compte Beszel) et
un agent par hôte (rôle `beszel_agent`). Les agents ouvrent eux-mêmes une
WebSocket vers le hub : aucun n'écoute de port.

Chaque moniteur Uptime Kuma de `tofu/pangolin_config` alerte sur Telegram et
ntfy (`local.alert_notification_ids`, `notifications.tf`) : Telegram ne passe
pas par Pangolin, ntfy si : il tourne sur la VM Pangolin même
([ADR 0037](adr/0037-ntfy-sur-la-vm-pangolin.md)), hors de la maison, pour
qu'une coupure de courant ou d'Internet chez soi ne coupe pas les alertes.
Les moniteurs de connexion SSH n'alertent que sur
Telegram ; ils couvrent tous les hôtes (`local.ssh_login_hosts`) sauf le NAS,
dont UGOS garde le système (ni `00-setup`, ni hook PAM : une connexion SSH au
NAS ne sonne pas, elle n'est que dans son journal). Plus de mail
depuis le 2026-10-29. ntfy qui ne joint plus les
téléphones (abonnement refusé, le 2026-10-29) ne se voit pas à son
healthcheck : toutes les 10 minutes, la VM Pangolin relit les relevés « Server
stats » de ntfy (`ntfy-subscribers-check.timer`, rôle `ntfy`) et pousse au
moniteur « ntfy : abonnés » (`cron_ntfy_subscribers.tf`), down quand aucun
abonné n'y figure sur 8 heures (un téléphone hors ligne une nuit
n'alerte pas).

Jetons pièges (rôle `canary`, `00-setup.yaml`) : de faux identifiants sur
docker, pi, pangolin, flip et newt-lxc, que personne n'a de raison de
toucher. Des clés AWS de canarytokens.org (`~/.aws/credentials`,
`/opt/s3-backup/.env`) alertent par courriel et sur le topic ntfy `canary`
dès qu'on s'en sert, même hors de l'hôte ; un fichier leurre
(`~/acces-secours.txt`) dont l'ouverture alerte et un compte SSH fictif
(`borg-restore`, inexistant) dont toute tentative alerte, guettés sur l'hôte
par `canary-watch.service`, alertent sur le topic `scripts`. Quand l'un
sonne : [runbooks/jeton-piege.md](runbooks/jeton-piege.md).

Cadence des sondes (`local.http_probe`, `uptime_globals.tf`, depuis le
2026-10-29) : chaque moniteur HTTP (healthchecks des applis, dashboard
Pangolin, sites externes) sonde toutes les 5 minutes, une seule requête par
appli (BookStack, FreshRSS et Nextcloud sont sondés sur la page où leur
racine redirige, `/login`, `/i/` et `/login`). Un échec met le moniteur en
PENDING et réessaie une minute plus tard ; seul le second échec d'affilée
passe DOWN et alerte : une coupure réelle alerte en 6 minutes au pire (un
peu plus quand l'appli ne répond plus du tout et que chaque essai attend son
`timeout`, 30 à 48 s), un raté isolé jamais. Le retour à UP se voit à la
sonde suivante, jusqu'à 5 minutes plus tard. À une sonde par minute, les healthchecks faisaient les deux tiers du
journal des requêtes de Pangolin (990k lignes sur 1,52M) et pesaient sur sa
base SQLite. Les moniteurs push gardent leur propre intervalle. Côté
Pangolin, Newt sonde chaque cible toutes les 60 s (10 s quand elle est en
échec), pour la page de maintenance et le `check "target_health"` du plan ;
la cible d'une appli en pause n'est plus sondée du tout.

### Homepage et ses widgets

Homepage (`home.sylvain.cloud`, rôle `homepage`) tourne avec trois conteneurs
d'appoint dans son projet, tous décrits plus bas : `kuma-summary` (état des
sondes et sauvegardes), `ical-filter` (agendas) et `apps-summary` (cartes de
quelques applis et du bus). Il en montre le résumé, groupe Administration :
sur le lien Beszel, le nombre de systèmes et combien sont en ligne ; une carte
Uptime Kuma, la page de statut publique `sylvain-dev`. Homepage les interroge
côté serveur. Les sauvegardes n'ont pas de page de statut publique (leurs
noms et leur état restent dans Uptime Kuma).

Le groupe Supervision, sous Administration, ajoute quatre cartes en lecture
seule, chacune à sa clé sops facultative (`docs/runbooks/rotation-des-secrets.md`,
« Widgets de Homepage ») : les sondes en panne, l'état de chaque sauvegarde et
celui des contrôles périodiques (carte Maintenance : vérificateurs apt du
lundi, quota de la Storage Box, tests de restauration, rotation des secrets
et test de la clé `secours`), lus dans `/metrics` d'Uptime Kuma avec une clé d'API qui n'ouvre que cette
route, par le petit conteneur `kuma-summary` (aucune page de statut, la clé
reste dans `compose.yaml`) ; CrowdSec (alertes des 24 dernières heures, IP
bannies depuis 4 h) compté dans VictoriaLogs, où le Vector de Pangolin envoie
déjà ses lignes, par un compte vmauth qui ne voit que le flux de CrowdSec : la
LAPI reste fermée sur Pangolin. Les cartes d'hôte passent le disque en rouge
à 80 % ; celui du NAS est `/volume1`. Détail : `ansible/roles/homepage/README.md`.

Le widget Beszel exige un superuser PocketBase : il a le sien
(`beszel_homepage_email`, `host_vars/docker` ; clé sops
`homepage_beszel_password`), que le rôle `beszel` crée par
`beszel superuser upsert`, distinct du compte administrateur. **Risque
accepté** (Sylvain, 2026-10-28) : un superuser lit et écrit tout le hub, donc
qui lit la configuration de Homepage (`0600`, VM docker) a la main sur Beszel.
Homepage 2.7.0 ne sait pas faire autrement : sa version 2 du widget se
connecte en dur par `collections/_superusers` (`src/widgets/beszel/widget.js`).

**Rétabli le 29/10/2026**, après une coupure le même jour. Le hub a des
« superuser IPs » (réglage PocketBase `superuserIPs`, posé dans l'interface :
une IP publique, plus `172.16.97.3` depuis le 29/10) : PocketBase vérifie le
mot de passe, puis répond 403 « You are not allowed to perform this
request. » à tout superuser venu d'une autre adresse
(`apis/record_helpers.go` de PocketBase 0.40.5, celui de Beszel 0.21.1 ; un
mauvais mot de passe donne 400). Homepage, sur newt, n'y est pas. D'où le réseau du widget, `beszel_homepage` (interne, `172.16.97.0/29`,
`host_vars/docker`) : créé par `dc@beszel` (hub en `172.16.97.2`), rejoint par
Homepage en `172.16.97.3`, son adresse source vers le hub. Le rôle `beszel`
ne bloque plus la play : un 403 prouve que le mot de passe est bon (depuis
l'hôte, la source est la passerelle Docker), et tout autre échec avertit et
fait omettre le widget pour le run.

Pour le rétablir après une coupure :

1. Dans l'interface PocketBase du hub (`https://monitoring.sylvain.cloud/_/`,
   depuis la maison : seule l'IP déjà listée y ouvre une session superuser),
   Settings → Application, volet « Superuser IPs » : ajouter `172.16.97.3`
   après l'IP existante (liste séparée par des virgules), sans la retirer.
   Puis, même page, volet « Rate limiting » : la règle `_superusers:auth`,
   10 requêtes par 3 s (voir plus bas, « Limite de connexion »).
2. `beszel_homepage_email: homepage@monitoring.sylvain.cloud` dans
   `host_vars/docker`, puis `ansible-playbook docker.yml --tags beszel,homepage`
   (les deux : `dc@beszel` crée le réseau que Homepage rejoint).
3. Le lien Beszel de Homepage montre les compteurs ; sinon, « Erreur API » du
   widget = adresse toujours refusée (403), ou, sur des cartes différentes à
   chaque rechargement, règle `_superusers:auth` absente (429).

Pour le couper : `beszel_homepage_email` vide, le même `--tags`, puis
`docker network rm beszel_homepage` sur la VM (`docker compose up` ne
supprime pas un réseau retiré du compose) et `172.16.97.3` retiré des
« Superuser IPs » (la règle `_superusers:auth` peut rester). Le compte du
widget reste sur le hub : le retirer à la main (interface PocketBase `/_/`) si
la coupure dure.

**Limite de connexion** (constat du 01/11/2026). Les limites de débit de
PocketBase sont actives sur le hub (Settings → Application, volet « Rate
limiting »), dont la règle `*:auth` : 2 connexions par IP toutes les 3 s.
Homepage 2.7.0 garde un jeton par carte (`src/widgets/beszel/proxy.js`, clé de cache suffixée du nom du
service) : ses huit cartes Beszel (le lien et sept hôtes) se connectent donc
chacune, en même temps, quand le cache est vide, soit à chaque redémarrage de
Homepage (tout déploiement qui touche sa configuration) et à l'expiration des
jetons superuser (24 h, tous à la fois). Deux passent, six reçoivent 429
« Too Many Requests. », affiché « Erreur API » ; chaque rechargement n'en
rattrape que deux, d'où des hôtes différents en erreur à chaque fois. Les
jetons obtenus restent en cache, d'où le retour à la normale ensuite.
Correctif (décidé le 01/11/2026, **pas encore posé sur le hub au 03/11/2026**) :
une règle `_superusers:auth` à 10 requêtes par 3 s, à poser dans l'interface
comme les « Superuser IPs » (seul un superuser écrit ces réglages par l'API, et
le rôle n'en a pas depuis l'hôte). Elle prime sur `*:auth` pour les seuls
superusers : les huit connexions passent (dix au plus : une carte par clé de
`beszel_agent_tokens`, plus le lien ; au-delà, relever la règle), `*:auth` reste
à 2 par 3 s pour les comptes Beszel, et aucune IP n'est exclue. Pour le vérifier
une fois posée : `systemctl --user restart dc@homepage` sur la VM, puis aucune
carte Beszel en « Erreur API » dès le premier chargement de Homepage.
Écartée : l'exclusion de `172.16.97.3`
(« Excluded IPs »), qui lèverait toute limite pour une adresse que tout
client direct peut annoncer. Ni l'une ni l'autre ne borne d'ailleurs un
client direct (le LAN sur `192.168.1.216:8090`, la VM, tout conteneur de
`newt`) : PocketBase compte par l'adresse de `X-Forwarded-For`
(`trustedProxy`, voir le risque accepté ci-dessous), que ce client change à
chaque essai. La limite par IP ne vaut que par Traefik, où la règle choisie
assouplit celle des superusers (environ 3 essais par seconde et par IP au
lieu de 0,7, quand l'exclusion l'aurait laissée à 0,7), sans la lever.

**Risque accepté** (Sylvain, 2026-10-29) : la liste d'IP ne protège que ce
qui passe par Traefik. Le réglage `trustedProxy` du hub (`X-Forwarded-For`,
IP la plus à droite, posé dans l'interface) vaut pour toute requête, d'où
qu'elle vienne : PocketBase ne vérifie pas qu'elle passe par un proxy. Par
`monitoring.sylvain.cloud`, Traefik ajoute la vraie IP en dernier : la liste
joue son rôle. Mais tout ce qui joint le hub en direct peut annoncer
`172.16.97.3` dans cet en-tête : le LAN sur le port publié
(`192.168.1.216:8090`, celui des agents du LAN), la VM elle-même
(`127.0.0.1:8090`) et tout conteneur du réseau `newt`, où le hub est
joignable. Seul le mot de passe, exigé partout, les arrête.

**Les autres widgets de Homepage.** Depuis le 29/10/2026, Homepage montre
aussi, sans aucune clé : la recherche
(DuckDuckGo), la date et l'heure, la météo de Talence (Open-Meteo, côté
serveur) ; une pastille d'état et de latence (`siteMonitor`, HEAD puis GET,
« up » jusqu'à 403) sur chaque lien dont l'adresse interne est connue. Pour
les applications de la VM docker, c'est la cible de Pangolin et le chemin de
sa sonde (champs `internal_url` et `site_monitor` de l'output
`homepage_links`), joints par le nom du conteneur sur newt ; l'Immich du Pi,
Jellyfin et Proxmox par leur IP du LAN (rôle `homepage`). Pas de pastille pour
flip (réseau privé de Hetzner, hors de portée de la VM docker), ni pour
immich-swipe, immich-selfie-timelapse, immich-kiosk et immich-power-tools (ports non publiés sur le Pi), ni
pour Pangolin et la page de statut.

Avec le superuser du widget Beszel : une carte par hôte (groupe Hôtes, une
par clé de `beszel_agent_tokens`, mode `systemId`), avec le CPU et la mémoire
de l'invité Proxmox pour la VM docker (100) et le LXC newt (200) quand le
jeton Proxmox existe.

Avec une clé sops chacun (vide : widget absent, la page se déploie sans) :
Proxmox, Pangolin, Speedtest Tracker et Immich, en lecture seule ; l'agenda
(liens publics iCal des agendas Nextcloud Perso et Top nous, une clé
chacun, servis par le chemin `/remote.php/*`
déjà ouvert sans SSO aux clients, `website_nextcloud.tf` ; Homepage ne les
lit pas lui-même : le conteneur `ical-filter` de son projet les récupère, en
retire les tâches et journaux, VTODO et VJOURNAL, que le widget afficherait
comme des événements datés de l'instant présent, et les lui sert sur le
réseau privé du projet, cache de 5 minutes ; détail dans le
[README du rôle](../ansible/roles/homepage/README.md)) ; et Jellyfin,
Karakeep, FreshRSS, Grocy, Papra et Dawarich. Les trois derniers,
comme les prochains passages du bus 31 à l'arrêt CREPS (flux temps réel
ouvert de Bordeaux Métropole, sans compte), passent par le conteneur
`apps-summary` du projet, sur newt, qui ramène leurs réponses à quelques
nombres. Création de chaque jeton, droits minimaux et `sops set` :
[runbooks/rotation-des-secrets.md](runbooks/rotation-des-secrets.md#widgets-de-homepage).

**Risque accepté** (Sylvain, 2026-10-29) : Jellyfin (clé d'API
d'administration) et Karakeep (clé d'API de l'utilisateur) n'ont pas de
jeton en lecture seule ; qui lit la configuration de Homepage (`0600`, VM
docker) peut donc administrer Jellyfin et écrire dans Karakeep. Même chose, acceptée
en posant leurs clés (2026-11-02), pour FreshRSS (le mot de passe d'API marque
lu et abonne ; l'API, coupée sinon, n'est ouverte qu'avec la clé, et seulement
sur newt : Pangolin n'ouvre aucun chemin autour du SSO) et Dawarich (une seule
clé par compte, qui écrit aussi des points) ; à accepter avec sa clé pour Grocy
(utilisateur dédié sans permission, mais l'API lit tout). Le widget Jellyfin
est rendu sans ses boutons pause/lecture (`enableMediaControl: false`).

```mermaid
flowchart LR
  subgraph lan["LAN"]
    subgraph vm["VM docker"]
      hub["hub Beszel<br/>publié sur 127.0.0.1 et 192.168.1.216:8090"]
      ad["agent docker"] -- "127.0.0.1:8090" --> hub
    end
    api["agent pi"] -- "192.168.1.216:8090" --> hub
    anas["agent NAS"] -- "192.168.1.216:8090" --> hub
    alxc["agent newt-lxc (binaire)"] -- "192.168.1.216:8090" --> hub
    apve["agent pve (binaire, S.M.A.R.T.)"] -- "192.168.1.216:8090" --> hub
  end
  subgraph hetzner["Hetzner"]
    ap["agent pangolin"]
    af["agent flip (via le NAT de Pangolin)"]
  end
  ap -- "https://monitoring.sylvain.cloud<br/>PASS /api/beszel/agent-connect<br/>+ jeton d'accès Pangolin" --> pg["Pangolin / newt"] --> hub
  af -- "idem" --> pg
```

- **Hôtes Hetzner** : par la ressource publique, sur le seul chemin
  `/api/beszel/agent-connect`, en PASS (les règles pays sautées : leur IP
  source est privée), avec un jeton d'accès Pangolin par agent
  (`website_beszel.tf`, sortie `beszel_agent_hub_headers`, envoyé en
  `HUB_HEADERS`). Sans jeton, rien n'atteint le hub.
- **Hôtes du LAN** : par le port publié sur la VM docker. Docker publie avant
  ufw, donc **l'interface du hub répond sans SSO à tout le LAN** : le compte
  Beszel (connexion par Pocket ID) y est la seule barrière.
- **Authentification d'un agent** : son jeton (`beszel_agent_tokens`, un par
  hôte, déclaré dans le `config.yml` du hub), la clé du hub
  (`beszel_hub_public_key`, le hub signe avec `beszel_hub_private_key`), puis
  son empreinte, que le hub fige à la première connexion. Un hôte reconstruit
  (dossier `data/` de l'agent perdu) est refusé : remettre son empreinte à
  zéro dans le hub (menu du système, jeton et empreinte).
- **`config.yml` fait autorité** : un hôte retiré de `beszel_agent_tokens`
  disparaît du hub avec son historique au redémarrage suivant.
- **Socket Docker** : jamais monté dans l'agent. Un proxy
  (`wollomatic/socket-proxy`, sidecar du compose de l'agent, sans réseau) ne
  laisse passer que les GET dont l'agent a besoin (liste des conteneurs,
  statistiques, version, info, logs d'un conteneur par son identifiant) : ni
  inspect, ni écriture. Newt a le même proxy (rôle `newt`, #853) : liste des
  conteneurs, inspect de lui-même et flux d'événements, rien d'autre. Ce
  socket ne sert qu'à la liste des conteneurs affichée par Pangolin : aucun
  routage n'en dépend.
- **Logs des conteneurs** : la fiche d'un conteneur dans l'interface
  (`CONTAINER_DETAILS=true` côté hub) montre ses 200 dernières lignes,
  demandées à l'agent à chaque ouverture et jamais stockées dans le hub. Tout
  compte Beszel qui voit le système les lit, et sur le LAN ce compte est la
  seule barrière : un token ou un mot de passe qu'une appli écrit dans ses
  logs y devient lisible. L'onglet inspect de la même fiche reste vide : le
  proxy le refuse (403 dans ses logs à chaque ouverture), parce que l'agent
  n'en retire que les variables d'environnement, pas les arguments de
  commande (le `--requirepass` du redis de nextcloud) ni les labels. Sur le
  LXC newt et l'hôte Proxmox (agent binaire, sans Docker), ni fiche de
  conteneur ni logs des services systemd suivis (`SERVICE_PATTERNS`) :
  l'utilisateur éphémère de l'unité (`DynamicUser`) n'est dans aucun groupe
  du journal, l'agent le trouve illisible et coupe ces logs
  (`SupplementaryGroups=systemd-journal` ouvrirait tout le journal).
- **Lancement** : `dc@beszel_agent` (unité user) sur docker, pi et flip ;
  `dc@beszel_agent` en unité système sur le NAS (`nas.yml`, à la main) ;
  `docker compose up -d` et la restart policy sur Pangolin (pas de
  `docker_service`) ; un service systemd sur le LXC newt (`lxc.yml`, à la
  main) et sur l'hôte Proxmox (`pve.yml`, à la main, en root sans become :
  pas de sudo sur l'hôte), qui lit aussi le S.M.A.R.T. de `sda`, le SSD M.2
  SATA qui porte toutes les VM et le LXC (`CAP_SYS_RAWIO`, groupe `disk` et
  `DeviceAllow=/dev/sda r` dans l'unité). L'hôte Proxmox n'a que cet agent, l'agent de journaux, l'alerte de
  connexion SSH (`ssh_login_notify`, un moniteur « SSH pve »), le vérificateur
  des mises à jour (ci-dessous) et son propre durcissement (`pve_hardening`) :
  ni `00-setup`, ni `security`.
- **Mises à jour** : ni l'hôte Proxmox ni UGOS ne se mettent à jour seuls ;
  la VM docker, le Pi, flip, Pangolin et le LXC newt n'installent seuls que
  Debian-Security (`unattended-upgrades`), Docker restant à la main exprès
  (redémarrer `dockerd` redémarre toutes les applis de l'hôte). Le rôle
  `update_notify` (`pve.yml`, `docker.yml`, `pi.yml`, `flip.yml`,
  `pangolin.yaml`, `lxc.yml`) publie chaque lundi sur le topic `scripts` de ntfy ce qui
  attend sur chacun de ces hôtes, et seulement s'il y a quelque chose
  (sécurité d'abord, puis Docker, Proxmox et noyaux ; priorité haute s'il y
  a de la sécurité) ; un moniteur push « Mises à jour <hôte> » par hôte pour
  un vérificateur mort. UGOS ne dit pas sans session de son interface si une
  mise à jour attend : rien ne le surveille, ses mises à jour se regardent
  dans l'interface. Procédure :
  [runbooks/mises-a-jour-hotes.md](runbooks/mises-a-jour-hotes.md).
- **Alertes** : déclarées par le rôle `beszel` (`beszel_alerts`, tag
  `beszel_alerts`) sur tous les systèmes : hôte muet 5 min, CPU à plus de
  80 % et mémoire à plus de 90 % sur 10 min, disque à plus de 85 % ;
  température au-dessus de 80 °C sur le Pi, le NAS et pve. La VM docker a des
  seuils plus serrés (CPU 70 %, mémoire 85 %, disque 80 %) et une alerte
  d'I/O wait au-delà de 20 % sur 15 min, où se lit la lenteur de son disque.
  Le S.M.A.R.T. (passage de PASSED à FAILED) prévient d'office, sans alerte à déclarer ; usure et secteurs en attente sont vus par le rôle `smart_check` (script hebdomadaire, ntfy sur une hausse) et non par Beszel ([runbooks/sante-des-disques.md](runbooks/sante-des-disques.md)). `config.yml` ne sait déclarer que les systèmes : alertes et
  canaux vivent dans la base du hub, par utilisateur, et le rôle les pose par
  l'API du hub (`127.0.0.1:8090`, connecté en superuser PocketBase
  `beszel_api_email`, que le rôle crée par `beszel superuser upsert`, le
  compte de l'administrateur n'ouvrant plus que par Pocket ID). Elles font
  autorité : une alerte ajoutée dans l'interface est supprimée au déploiement
  suivant. Envoi par e-mail (SMTP Infomaniak réglé dans l'interface du hub),
  et par Telegram (URL shoutrrr) : les clés sops `beszel_telegram_bot_token`
  et `beszel_telegram_chat_id` existent, le rôle pose donc les deux canaux.
  Rien dans le dépôt ne dit que ce test a tourné de bout en bout : avant de
  s'y fier, `ansible-playbook docker.yml --tags beszel_alerts_test` (le
  bouton « Test » des réglages, `POST /api/beszel/test-notification` ; il
  refuse de tourner sans canal Telegram). Si la VM docker tombe,
  Beszel se tait : Uptime Kuma (hors VM) le voit par le moniteur
  `Healthcheck Beszel`.
- **Limites connues** : sur le Pi, le contrôleur cgroup mémoire, coupé par
  le firmware, est réactivé par `cgroup_enable=memory` (#846) ; son S.M.A.R.T.
  passe par un pont USB RTL9210 (`-d sntrealtek`), non vérifié avant
  déploiement ; le LXC newt (non privilégié) ne voit ni S.M.A.R.T. ni
  capteurs fiables, mais son CPU, sa mémoire, son disque et `newt.service`.
- **Clé SSH de la CI** (rôle `ci_key_audit`, docker) : toutes les 10 minutes,
  `ci-key-audit.timer` compare les connexions de cette clé, lues dans
  VictoriaLogs, aux runs GitHub du déploiement ; hors de tout run, ntfy urgent et
  Telegram, après coup (ADR 0027). Moniteur « Clé de CI : contrôle ».
- **Alertes sur les journaux** (rôle `log_alerts`, docker) : toutes les
  5 minutes, `log-alerts.timer` rejoue des requêtes LogsQL sur VictoriaLogs
  (rafale de 5xx de Traefik par routeur, kill OOM ou code 137, borgmatic
  muet 26 h ou en échec) et alerte sur ntfy (topic `scripts`). Moniteur
  « Alertes sur les journaux » : tombe si le contrôle devient aveugle.
  Seuils et détail : `ansible/roles/log_alerts/README.md`.
- **Rapport mémoire hebdomadaire** (rôle `mem_report`, docker, pi et flip,
  hors Beszel) : chaque lundi à 09:00, `mem-report.timer` lit le cgroup v2 de
  chaque conteneur (`memory.max`, `memory.peak`, `memory.current`,
  `memory.events`) et publie sur ntfy (topic `scripts`, jeton
  `ntfy_scripts_token`) un message par hôte : à agrandir (pic à 80 % de la
  limite ou plus, ou OOM-kill), à réduire (pic sous 25 %, s'il libère
  64 Mio au moins), sans limite, chacun avec une limite suggérée de 2x le
  pic, arrondie (doctrine des limites, [conventions/resource-limits.md](conventions/resource-limits.md)). `memory.peak` et
  `memory.events` repartent de zéro avec le conteneur : un pic mesuré sur
  moins de 7 jours est signalé, et un redémarrage automatique après une
  mise à jour du noyau remet tout l'hôte à zéro. Un OOM-kill du processus
  principal, suivi d'un redémarrage du conteneur, n'apparaît que par
  `redémarré xN` (le nouveau cgroup a perdu le compteur), et un conteneur
  relancé depuis moins de 7 jours n'est jamais proposé à la réduction. À la
  main : `sudo systemctl start mem-report`, le texte complet (lignes coupées
  du message ntfy comprises) dans
  `journalctl -u mem-report`. En tête du message, les conteneurs dont
  `memory.max` n'est pas le `mem_limit` de leur compose : un conteneur créé
  sans contrôleur mémoire (le Pi avant #846) reste sans limite, et Compose ne
  le voit pas ; il faut le recréer (`docker compose up -d --force-recreate
  <service>`), un redémarrage ne suffit pas.
- **Rapport mensuel des coûts** (rôle `cost_report`, VM docker) : chaque
  matin, `cost-report.timer` relit Hetzner (jeton de projet en lecture
  seule : serveurs, sauvegardes, IP, volumes et Storage Box au tarif
  courant, l'API n'ayant pas de facture) et les
  abonnements fixes déclarés dans le dépôt (PikaPods, kDrive…,
  `defaults/main/abonnements.yml` du rôle). Le 1er du mois, il publie sur
  ntfy (topic `scripts`) le total du mois dernier et son détail par source ;
  chaque jour, la carte Coûts de Homepage (groupe Administration) montre le
  mois dernier et le mois en cours à date. Une source sans clé est « non
  configurée » et le rapport sort quand même. Détail, création des clés :
  [README du rôle](../ansible/roles/cost_report/README.md).

## Les journaux (VictoriaLogs)

Beszel montre les 200 dernières lignes d'un conteneur, à la demande ;
VictoriaLogs garde tous les journaux de tous les hôtes **30 jours** et les
interroge en LogsQL. Version légère (#79,
[ADR 0011](adr/0011-journaux-victorialogs.md), « acceptée ») : VictoriaLogs
seul, ni Grafana ni métriques. Rôle `victoria_logs` sur la VM docker, interface (vmui)
sur `https://logs.sylvain.cloud/select/vmui/`, derrière le SSO puis le SSO de
vmauth par Pocket ID (groupe `victoria-logs`) ; le compte vmauth `sylvain`
(sops `victoria_logs_ui_password`) ne sert plus qu'aux requêtes des scripts
(`ci_key_audit` et `log_alerts`, par `127.0.0.1`).

- **Deux conteneurs** : `victoria-logs` (le stockage) n'est que sur un réseau
  interne ; `victoria-logs-auth` (vmauth) est seul à le joindre, sur `newt`
  (cible de Pangolin) et publié sur `127.0.0.1:9428` et
  `192.168.1.216:9428`. VictoriaLogs n'a pas de comptes : sans vmauth, tout
  conteneur de `newt`, et tout le LAN par le port publié (Docker publie avant
  ufw), lirait les journaux. vmauth répond 401 à tout sauf `/health`.
- **Comptes** : `sylvain` voit tout ; un compte par agent
  (`victoria_logs_agent_passwords`, un mot de passe par hôte) ne peut
  qu'écrire, sur le seul chemin `/insert/jsonline` : ni lecture, ni
  suppression. Un hôte compromis peut écrire de faux journaux, pas lire ceux
  des autres.
- **Rétention** : `-retentionPeriod=30d`, et un plafond strict de 5 Gio
  (`-retention.maxDiskSpaceUsageBytes`) au-delà duquel les partitions
  journalières les plus anciennes partent avant les 30 jours (un hôte qui
  boucle sur une erreur). Données sur le disque local de la VM
  (`/opt/apps/victoria_logs/data`), jamais sur le NAS.
- **Agents** (rôle `log_agent`, Vector 0.60, un par hôte) : le journal
  systemd (unités user comprises) et, là où Docker tourne, la sortie de
  chaque conteneur par la source `docker_logs`, à travers son propre proxy du
  socket (GET seulement : liste, événements, inspect et logs d'un conteneur
  par son identifiant ; inspect est nécessaire à Vector, contrairement à
  Beszel, et lui montre l'environnement des conteneurs, qu'il ne garde pas).
  Sous `dc@`, `docker compose up` recopie déjà la sortie des conteneurs dans
  le journal (« conteneur  | ligne ») : ces copies sont écartées, la source
  docker les a avec le nom du conteneur. Sur Pangolin, aussi le journal
  d'accès de Traefik (chaînes de requête retirées : `p_token`, liens de
  partage ; les envois des agents eux-mêmes écartés) et les alertes et
  décisions de CrowdSec, extraites de sa sortie (champs `crowdsec`,
  `client_ip`, `scenario`). Champs de flux : `host`, `source` (`journald`,
  `docker`, `traefik`), `unit`, `container` ; les sessions SSH et les unités
  transitoires y sont repliées (`session.scope`, `run.service`, nom exact dans
  `unit_instance`), sans quoi chaque connexion ouvrirait un flux.

  | Hôte | Mode | Vers vmauth par |
  |---|---|---|
  | docker | `dc@log_agent` | `127.0.0.1:9428` |
  | pi | `dc@log_agent` | le LAN, `192.168.1.216:9428` |
  | NAS | `dc@log_agent` (unité système), journal d'UGOS en lecture seule | le LAN |
  | newt-lxc | binaire Vector, service systemd (`DynamicUser`, groupe `systemd-journal`), journal seulement | le LAN |
  | pve | le même binaire (`pve.yml`, à la main, sauté tant que son compte vmauth n'est pas dans SOPS) | le LAN |
  | pangolin | `docker compose up -d` (pas de `docker_service`) | `https://logs.sylvain.cloud` |
  | flip | `dc@log_agent` | `https://logs.sylvain.cloud`, par le NAT de Pangolin |

  Les hôtes Hetzner passent par la ressource publique, sur le seul chemin
  `/insert/jsonline`, en PASS (règles pays sautées : IP source privée), avec
  un jeton d'accès Pangolin par agent (sortie `log_agent_access_tokens`) ;
  vmauth exige encore leur compte. Sur le LAN, le compte de l'agent passe en
  clair, comme le jeton Beszel : il n'ouvre que l'écriture.
- **Secrets des agents** : `secrets.json` (0600 root), lu par le backend
  `file` de Vector ; en binaire, remis à l'unité par `LoadCredential`, comme
  `vector.yaml` (les deux à root en 0600). Jamais
  `${VAR}` : Vector 0.60 n'interpole plus l'environnement sans
  `--dangerously-allow-env-var-interpolation`.
- **Pertes** : le curseur du journal et la position dans le journal d'accès
  n'avancent qu'une fois le lot accepté par VictoriaLogs : une coupure ne perd
  rien tant que l'hôte garde ses lignes. La source docker n'a pas ce suivi :
  ce qu'un conteneur écrit pendant un arrêt de l'agent manque.
- **Pas de sauvegarde** : des journaux se reproduisent (chaque hôte garde son
  journald) et leur perte ne coûte que l'historique. Pas de moniteur
  « Backup », pas d'entrée dans le test de restauration. La configuration est
  dans git, les mots de passe dans sops.
- **Supervision** : Pangolin et le moniteur `Healthcheck VictoriaLogs`
  sondent le `/health` de vmauth (servi sans compte) : ils voient vmauth,
  pas le stockage, dont l'image (distroless) n'a aucun binaire de
  healthcheck.
- **Poids** : stockage plafonné à 320 Mio (`mem_limit`, caches à 60 %), vmauth
  à 64 Mio ; chaque agent conteneur à 256 Mio (pics de 105 à 163 Mio, tableau de l'ADR 0011), plus 32 Mio pour son proxy du
  socket (`MemoryMax=128M` en binaire) ; pas de `cpus`. Volume attendu : quelques centaines de Mio de
  journaux bruts par jour, tous hôtes compris, qu'il compresse d'un facteur
  10 environ, soit de l'ordre de 1 à 2 Gio pour 30 jours, sous le plafond.
- **Mesure, faite le 2026-11-09** (tableau et réserves dans l'ADR 0011) :
  `memory.peak` du stockage, de vmauth et des agents
  (`/sys/fs/cgroup/system.slice/docker-<id>.scope/memory.peak`), l'I/O wait de
  la VM docker dans Beszel, la place prise
  (`du -sh /opt/apps/victoria_logs/data`). Plafonds gardés ; à relire si un
  événement `max` apparaît. Trop lourd pour la VM : retour arrière
  ci-dessous, et l'ADR passe en « rejetée ».
- **Retour arrière** : d'abord les agents, `log_agent` retiré des playbooks
  puis, sur chaque hôte, `dc@log_agent` arrêté et `/opt/apps/log_agent` (ou
  `/volume1/docker/log_agent`) supprimé par le même `decommission_app`
  (service `log_agent`), `docker compose down` dans `/opt/apps/log_agent` sur
  Pangolin, `log-agent.service` désactivé et `/usr/local/lib/log-agent`,
  `/etc/log-agent` supprimés sur le LXC ; `website_victoria_logs.tf` perd
  alors sa règle et ses jetons. Puis le serveur : retirer le rôle de
  `docker.yml`, puis
  `ansible-playbook docker.yml --tags decommission -e decommission_app_confirm=true
  -e decommission_app_service=victoria_logs
  -e decommission_app_base_path=/opt/apps/victoria_logs` (rien côté
  borgmatic : aucune sauvegarde), supprimer `website_victoria_logs.tf`, son
  entrée de `local.websites` et le slug `victoria-logs` de `roles.tf` (puis
  `tofu apply`), et les clés sops `victoria_logs_*`. Rien d'autre n'en
  dépend : aucune appli ne lit VictoriaLogs.
