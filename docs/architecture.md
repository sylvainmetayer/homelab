# Architecture du homelab

La carte à garder en tête quand quelque chose casse (en schémas : [carte.md](carte.md)).

| Pour | Aller à |
|---|---|
| Le détail des conventions | [AGENTS.md](../AGENTS.md) (index) ; rôles : leur README.md ; transverses : [conventions/](conventions/ansible.md) |
| Une panne | [runbooks/](runbooks/README.md) |
| Le pourquoi d'un choix | [adr/](adr/README.md) |

## Le chemin d'une requête

```mermaid
flowchart TD
  user([Navigateur])
  cfpages["Cloudflare Pages<br/>sites statiques"]
  user -- "HTTPS 443<br/>DNS OVH *.sylvain.cloud / *.sylvain.dev" --> traefik
  user -. "planning.sylvain.dev, ref.…<br/>(CNAME, hors Pangolin)" .-> cfpages

  subgraph pangolin_vm["VM Pangolin (Hetzner, IP publique)"]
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
```

Les tunnels qui partent de Gerbil, un par hôte (les détails du NAS et du PC de Sylvain suivent) :

```mermaid
flowchart LR
  gerbil["Gerbil<br/>sur la VM Pangolin"]

  subgraph home["Maison (réseau local)"]
    newt_docker["VM docker (Proxmox, id 100)<br/>newt (dc@newt)"] -- "réseau docker newt" --> app1["rss, nextcloud, …<br/>(dc@service)"]
    newt_pi["Raspberry Pi<br/>newt"] --> immich["immich"]
    newt_lxc["LXC newt (Proxmox, id 200)<br/>site proxmox-lxc"] --> lan["ressources privées :<br/>docker-apps.internal, pi.internal,<br/>NAS, Proxmox"]
    newt_nas["NAS Ugreen<br/>newt (dc@newt), site nas"]
    newt_pc["PC de Sylvain (Fedora, GNOME)<br/>POC support à distance<br/>newt (newt.service), site pc-sylvain"]
  end

  subgraph netcup["VPS netcup demo-planning (IP dans SOPS)"]
    newt_demo["newt"] --> demo["démos Flip Planning et Ardoise (publiques),<br/>Guestroll"]
  end

  subgraph hetzner_priv["Hetzner, réseau privé 10.0.0.0/16"]
    newt_flip["flip (10.0.1.10, sans IP publique)<br/>newt"] --> fp["flip_planning (prod),<br/>promptoramix, openpost"]
  end

  gerbil == "tunnel WireGuard" ==> newt_docker
  gerbil == tunnel ==> newt_pi
  gerbil == tunnel ==> newt_lxc
  gerbil == tunnel ==> newt_nas
  gerbil == tunnel ==> newt_pc
  gerbil == tunnel ==> newt_demo
  gerbil == tunnel ==> newt_flip
```

Le détail du NAS et du PC de Sylvain :

```mermaid
flowchart LR
  subgraph nas["NAS Ugreen (192.168.1.137)"]
    newt_nas["newt (dc@newt)<br/>site nas"] -- "réseau docker newt,<br/>443 et 8443" --> traefik_nas["nas-proxy (dc@nas_proxy)<br/>media. et nas.sylvain.cloud, privés"]
    relay_nas["nas-proxy-443 (dc@nas_proxy)<br/>443 de l'hôte, réseau hôte"] -- "TCP + PROXY v2, 8444" --> traefik_nas
    traefik_nas -- "réseau privé media" --> jellyfin[jellyfin]
    traefik_nas -- "IP LAN, 9999" --> ugos[interface d'UGOS]
    traefik_nas -- "réseau<br/>mediamanager_proxy" --> mediamanager["HolyArrs (à l'essai)<br/>qBittorrent<br/>derrière gluetun"]
  end

  subgraph pc["PC de Sylvain (Fedora, GNOME), POC support à distance"]
    newt_pc["newt (newt.service)<br/>site pc-sylvain"] -- "127.0.0.1:5901" --> relay_vnc["grd-vnc-relay<br/>(ouvre le TLS anonyme de GNOME)"]
    relay_vnc -- "127.0.0.1:5900" --> grd["GNOME Remote Desktop<br/>VNC de la session ouverte"]
  end
```

1. Le DNS (`tofu/dns`, chez OVH) envoie tous les sous-domaines vers l'IP publique de Pangolin.
2. **Traefik** termine le TLS (certificats Let's Encrypt dans `/opt/pangolin/config/letsencrypt`).
3. Le **bouncer CrowdSec** répond 403 aux IP bannies (scénarios sur le journal d'accès, liste communautaire ; jamais la maison : [runbooks/crowdsec.md](runbooks/crowdsec.md)).
4. **Badger**, le middleware de Pangolin, applique les règles de la ressource : chemins publics (priorités 1 à 9), pays FR et DE (10, 11), pays de voyage (20), tout le reste refusé (99). Le SSO vient ensuite. Ce qui passe sans lui, appli par appli : [acces-mobile.md](acces-mobile.md).
5. **Gerbil** porte les tunnels WireGuard. Chaque hôte fait tourner un **Newt** qui ouvre un tunnel *sortant* vers Pangolin : aucun port entrant n'est ouvert à la maison ni sur flip.
6. Newt joint le conteneur par son nom sur le réseau Docker `newt` : un conteneur absent de ce réseau est injoignable, même s'il tourne. Les applis de `newt_app_networks` sont chacune seules avec Newt sur `newt-<nom>` à la place ([ADR 0045](adr/0045-un-reseau-par-appli-qui-croit-remote-user.md)).
7. Si toutes les cibles d'une ressource échouent leur healthcheck, Pangolin sert sa **page d'erreur** (code 503 ; 502 ou 504 avant que la sonde ait conclu), qui montre à quel endroit la chaîne est coupée. Le moniteur Uptime Kuma lit ces codes comme DOWN (`tofu/pangolin_config/maintenance.tf`).

Tout ce routage (ressources, cibles, règles, rôles SSO, moniteurs Uptime Kuma) est déclaré dans `tofu/pangolin_config/` : une entrée de `local.websites` par appli (`website_<app>.tf`), aucun label Docker.

### Ressources hors du modèle « SSO partout »

Chacune se relit dans son `website_<app>.tf` ; la liste des chemins ouverts est dans [acces-mobile.md](acces-mobile.md).

| Ressource | Hôte | Particularité |
|---|---|---|
| `pwpush.sylvain.cloud` (Enclosed) | VM docker | Notes chiffrées à usage unique pour remettre un jeton renouvelé. Lecture (`local.enclosed_read_paths`) ouverte sans SSO de tout pays, création derrière le SSO. La clé ne quitte jamais le fragment du lien. |
| `sante.sylvain.cloud` (HealthLog) | VM docker | Les notifications Withings (`/api/withings/webhook/<secret>`, un segment, sans filtre pays : Withings appelle de ses serveurs), les quatre adresses de l'appli Android HealthLog Sync, les boutons du rappel d'humeur (`/api/notifications/action/<jeton>`) et l'OAuth du MCP passent sans SSO. |

### Redirections, support à distance, sites statiques

- **Redirections de domaine** faites par Pangolin (`pangolin_redirect`, `tofu/pangolin_config/redirects.tf`, Pangolin 1.25, Badger v1.8.0) : `sylvain.dev` vers `https://www.sylvain.dev` (permanente, chemin conservé), `memoire.epsi.sylvainmetayer.fr` vers le PDF du mémoire (temporaire). Elles passent avant toute ressource et avant le SSO, sans règles de pays. Reste dans Traefik le service worker de retrait de `sylvain.dev` (`pangolin_service_worker_retirements`, à retirer après le 04/01/2027), en priorité 3000, au-dessus de la bande 1001-2000 des redirections de Pangolin.
- **Support à distance** (POC) : prise en main d'un PC depuis un navigateur, par une ressource Pangolin publique en mode `vnc` (client web servi par Pangolin, pont fait par le Newt du site), derrière le SSO, le rôle `support` et les règles FR/DE (`tofu/pangolin_config/remote_support.tf`). Le PC n'ouvre aucun port : son Newt vise la boucle locale. Sur le poste de Sylvain (`ansible/pc-support.yml`), GNOME Remote Desktop n'offre que le TLS anonyme, que le client du navigateur ne négocie pas : le relais local `grd-vnc-relay` l'ouvre à sa place. Le RDP du navigateur est refusé par GNOME (pas de pipeline graphique). Ces sites ne sont pas dans l'alerte « Site hors ligne ». Mise en place et démontage : [runbooks/support-a-distance.md](runbooks/support-a-distance.md) ; PC de la famille (Debian, Windows), à la main : [runbooks/support-a-distance-famille.md](runbooks/support-a-distance-famille.md).
- **Cloudflare Pages**, hors Pangolin : `planning.sylvain.dev` (page produit de Planning Équipes, `tofu/planning`), `ardoise.sylvain.dev` (présentation d'Ardoise, `tofu/ardoise`) et `kdvc.sylvain.dev` (présentation de kdvc, `tofu/kdvc`), comme `tofu/ref`, `tofu/site`, `tofu/1y` et `tofu/docs` (`docs.sylvain.cloud`, ce dossier `docs/` : [site README](../docs-site/README.md)). Leur CNAME prime sur le joker `*.sylvain.dev` (ou `*.sylvain.cloud`).

### Le NAS : privé partout

Jellyfin, HolyArrs et l'interface d'UGOS ne sont pas publics et ont **une seule adresse**, à la maison comme dehors avec le client Pangolin : `https://media.sylvain.cloud`, `https://nas.sylvain.cloud`, `https://holyarrs.sylvain.cloud` (plus `qbittorrent.`, pour le seul rôle `mediamanager-admin` ; MediaManager et Prowlarr sont en pause depuis le 28/12/2026, remplacés par HolyArrs, et `mediamanager.` comme `prowlarr.` gardent leur nom). Schéma : [carte.md](carte.md#le-nas-prive-partout).

- **DNS** : le A public de chacun (`tofu/dns/media.tf`, `tofu/dns/nas.tf`, `tofu/dns/mediamanager.tf`, `tofu/dns/holyarrs.tf`) vise l'IP **LAN** du NAS (192.168.1.137) et prime sur le joker `*.sylvain.cloud`.
- **TLS** : un Traefik propre au NAS (`nas-proxy`, rôle `nas_proxy`, unité `dc@nas_proxy`) termine le TLS avec un certificat Let's Encrypt obtenu par DNS-01 OVH, puis passe à Jellyfin (réseau privé `media`), à l'interface d'UGOS (IP LAN, 9999) et à HolyArrs et qBittorrent (réseau `mediamanager_proxy` ; les deux tournent dans le réseau de `gluetun`, tunnel WireGuard avec coupe-circuit, [README du rôle](../ansible/roles/mediamanager/README.md)).
- **Dehors** : une ressource privée Pangolin du même nom (alias) vise `nas-proxy` sur le réseau `newt`, en TCP 443 et 8443, via le Newt du site `nas` (rôles `jellyfin`, `mediamanager-admin`). L'interface d'UGOS passe par la ressource privée `nas.sylvain.cloud` du site `proxmox-lxc` (TCP 22, 443, 445, 8443, 9999). Secours : `http://192.168.1.137:9999`.
- **Deux ports** (8443 et 443), parce que le 443 du NAS n'est à nous que tant que la redirection HTTPS de l'interface d'UGOS reste décochée (sinon son nginx y répond par un 307 vers `:9443`). Le 8443 est publié par Docker sur `nas-proxy` et ne dépend de rien. Le 443 est tenu par un relais, `nas-proxy-443` (second service du même compose) : un Traefik en réseau hôte qui passe chaque connexion TCP à `nas-proxy` (entrée `8444`, PROXY protocol v2 pour garder l'IP du client). Si une mise à jour d'UGOS recoche la case, le relais sort et Docker le relance chaque minute, `nas-proxy` et le 8443 tournent, et `--tags nas_proxy` échoue en le disant. Si le relais tient déjà le 443 quand nginx redémarre avec la case recochée, c'est nginx qui échoue, et toute l'interface d'UGOS avec lui ; secours en SSH : `docker stop nas-proxy-443`, redémarrer nginx, décocher la case, `docker start nas-proxy-443`. Un 443 publié par Docker aurait au contraire empêché tout le conteneur de démarrer. Le port 80 reste au nginx d'UGOS (le DNS-01 n'en a pas besoin). Détail : [README de `nas_proxy`](../ansible/roles/nas_proxy/README.md), [mises-a-jour-hotes.md](runbooks/mises-a-jour-hotes.md).
- **Supervision** : l'Uptime Kuma de PikaPods ne joint pas ces noms. Le NAS vérifie lui-même l'échéance des certificats chaque matin (`nas-proxy-cert-check.timer`, moniteur « Certificats NAS », rouge sous 14 jours ou sans nouvelles depuis deux jours) et la santé de Jellyfin et de HolyArrs toutes les 5 minutes (`nas-health-check.timer`, moniteur « Healthcheck NAS », le message nomme l'appli en échec).

Mode d'emploi de Jellyfin (applis, cast, dépôt et nommage des fichiers, transcodage, ffmpeg 1080p) : [media.md](media.md).

## Le fournisseur d'identité, une exception

`id.sylvain.cloud` (Pocket ID, [ADR 0030](adr/0030-pocket-id-fournisseur-identite-pilote.md)) est la seule adresse publique qui ne passe ni par le mur SSO ni par le filtre FR/DE : le Traefik de Pangolin la route directement vers le conteneur `pocket-id` de la même VM (un routeur du fichier dynamique, pas une ressource), derrière la limite de débit par IP, CrowdSec et les en-têtes de l'entrypoint. Sur le mur, un login Pocket ID crée un utilisateur externe dont les rôles sont ceux de ses groupes Pocket ID (un groupe par rôle d'appli) ; les comptes internes restent gérés dans Pangolin. Parcours complet, par appli : [login-unifie-applis.md](login-unifie-applis.md). Procédure et secours : [runbooks/pocket-id.md](runbooks/pocket-id.md).

## Où tourne quoi

| Hôte | Où | Créé par | Configuré par | Ce qui tourne |
|---|---|---|---|---|
| `pangolin` | Hetzner Cloud (nbg1), IP publique | `tofu/pangolin` | `ansible/pangolin.yaml` | pile Pangolin (`pangolin.service`, unité **système**, root), NAT du réseau privé (`nat-gateway.service`), ufw + fail2ban, CrowdSec (HTTPS), Pocket ID (`id.sylvain.cloud`), ntfy (`ntfy.sylvain.cloud`, [ADR 0037](adr/0037-ntfy-sur-la-vm-pangolin.md)) |
| `flip` | Hetzner Cloud (fsn1), **sans IP publique** | `tofu/pangolin/flip.tf` | `ansible/flip.yml` | Flip Planning (prod), Promptoramix, OpenPost |
| `docker` | VM Proxmox 100 (3 cœurs, 12 Gio, sur le SSD M.2 SATA de l'hôte) | `tofu/proxmox` | `ansible/docker.yml` | toutes les autres applis |
| `pi` | Raspberry Pi, réseau local | à la main | `ansible/pi.yml` | Immich (avec Power Tools, Selfie Timelapse et Gazette), Blocky (conteneur) ; hors de Proxmox pour isoler Immich ([ADR 0020](adr/0020-garder-le-raspberry-pi-pour-immich.md)) |
| `demo-planning` | VPS netcup (VPS Lite 1) commandé dans la console netcup, hôte statique de l'inventaire (IP dans SOPS : `demo_planning_ansible_host`), SSH ouvert à Pangolin seul | à la main | `ansible/demo-planning.yml`, à la main seulement | démo publique de Flip Planning ([ADR 0038](adr/0038-demo-planning-publique.md)), démo publique d'Ardoise ([ADR 0042](adr/0042-demo-publique-d-ardoise.md)), Guestroll ([ADR 0039](adr/0039-guestroll-sur-demo-planning.md)), Newt du site `demo-planning`, borgmatic (sous-compte `demo-planning`), agents Beszel et de journaux |
| LXC newt | conteneur Proxmox 200 | `tofu/proxmox` | `ansible/lxc.yml`, à la main seulement (rôles `security`, `newt_service`, `beszel_agent`, `log_agent`, `update_notify`, `blocky` ; identifiants lus dans l'état `pangolin_config`) | Newt du site `proxmox-lxc` (ressources privées du réseau local), Blocky (binaire) |
| NAS | Ugreen (UGOS Pro), réseau local, 192.168.1.137 | à la main | `ansible/nas.yml`, à la main seulement | exports NFS, Jellyfin, apprentissage automatique d'Immich (`immich_ml`), Traefik du NAS (`nas_proxy`), Newt du site `nas`, copie de kDrive, miroir des dépôts GitHub (`git_mirror`), copie froide des médias chez OVH (`media_cold`), HolyArrs (à l'essai, MediaManager en pause), borgmatic en conteneur ; stockage des sauvegardes vzdump |
| `pve` | hôte Proxmox VE, réseau local | à la main | `ansible/pve.yml`, à la main seulement | la VM docker et le LXC newt ; agent Beszel, agent de journaux, alerte de connexion SSH, test de restauration vzdump, avis de mises à jour, durcissement `pve_hardening` (SSH par clé seule, pare-feu PVE en DROP sauf le LAN sur 22 et 8006, dépôt sans abonnement, zone SDN inutile retirée ; secours : [runbook](runbooks/proxmox-injoignable-apres-durcissement.md)) |
| PC de Sylvain | poste Fedora, réseau local | à la main | `ansible/pc-support.yml`, à la main seulement (localhost, `-K`) | POC support à distance : Newt du site `pc-sylvain` (`newt.service`, au boot), GNOME Remote Desktop (VNC de la session, RDP de GDM), relais `grd-vnc-relay` (service utilisateur), règles firewalld qui gardent 5900 et 3389 hors du LAN |
| Storage Box | Hetzner | `tofu/pangolin` | `ansible/backup.yaml` | dépôts Borg |
| Cloudflare Pages | Cloudflare | `tofu/planning`, `tofu/ardoise`, `tofu/ref`, `tofu/site`, `tofu/1y`, `tofu/docs`, `tofu/kdvc` | le dépôt de chaque site | sites statiques (`planning.sylvain.dev`, `docs.sylvain.cloud`…), hors Pangolin |

Sur `docker`, `pi`, `flip` et `demo-planning`, chaque appli est un projet Compose dans `/opt/apps/<service>`, lancé par l'unité systemd **utilisateur** `dc@<service>` de `sylvain` (modèle `ansible/roles/docker_service`) ; Newt lui-même est `dc@newt`. Sur le NAS, le même modèle tourne en unité **système**, root, sous `/volume1/docker/<service>`.

**flip** n'a pas d'IP publique (choix assumé, Pangolin en point unique : [ADR 0019](adr/0019-flip-sans-ipv4-publique.md)) :

- il sort sur Internet par Pangolin : route `0.0.0.0/0` du réseau privé vers Pangolin (`hcloud_network_route.nat`, `tofu/pangolin/nat.tf`), MASQUERADE posé par `nat-gateway.service` (rôle `nat_gateway`), route par défaut et DNS maintenus côté flip par `nat-client-watchdog` (rôle `nat_client`) ;
- SSH par rebond sur Pangolin (`mise run ssh_flip` dans `ansible/`, ProxyCommand généré par `ansible/inventory/hetzner.py`) ;
- `flip.internal` (ressource privée Pangolin) passe par le Newt de flip lui-même : jamais pour Ansible, une play qui relance newt couperait sa propre connexion.

## Le DNS de la maison (Blocky)

Blocky est aujourd'hui le DNS du seul poste de Sylvain (réglé sur le poste ; le reste de la maison utilise le DNS de la Bbox ; bascule du DHCP de la Bbox reportée, à réévaluer vers mars 2027). Deux résolveurs (rôle `blocky`, [ADR 0012](adr/0012-filtrage-dns-blocky.md)) : le LXC newt (192.168.1.200, binaire, `lxc.yml`) et le Pi (192.168.1.96, conteneur publié sur son IP LAN seule, `pi.yml`). Constaté par Sylvain (décembre 2026) : Blocky du Pi arrêté, son poste n'a plus d'Internet du tout ; le contournement est dans [dns-blocky.md](runbooks/dns-blocky.md#contournement-durgence). Schéma : [carte.md](carte.md#le-dns-de-la-maison). Procédures : [runbooks/dns-blocky.md](runbooks/dns-blocky.md).

- **Amont** : DNS-over-TLS vers DNS4EU (sans filtre) et Mullvad (`parallel_best`), amorcé par leurs IP (`bootstrapDns`) : ni le `resolv.conf` de l'hôte ni la Bbox ne sont nécessaires. Cache et préchargement des noms fréquents.
- **Filtrage** : HaGeZi Pro (publicités, traqueurs) et HaGeZi TIF medium (malveillants), téléchargées chaque jour, copie gardée sur disque ; réponse `0.0.0.0`. Exceptions : `blocky_allowlist`, par PR. Groupes par client possibles (`blocky_client_groups`), un seul aujourd'hui.
- **Noms locaux** : le domaine `lan` (noms du DHCP de la Bbox, `pi.lan`, `data.lan`…) et la zone inverse du LAN sont renvoyés à la Bbox ; `pve.lan`, `docker.lan`, `nas.lan`, `newt-lxc.lan` sont déclarés dans le rôle.
- **Rebinding** : une réponse publique qui pointe dans le LAN est vidée, sauf pour les noms du NAS (`media.`, `nas.`, `mediamanager.`, `holyarrs.`, `prowlarr.` et `qbittorrent.sylvain.cloud`, `blocky_rebinding_allowed_domains`).
- **Aucun journal des requêtes.**
- **Supervision** : chaque hôte vérifie son Blocky toutes les 5 minutes (`blocky-check.timer` : un nom qui résout, un nom bloqué) et pousse aux moniteurs « DNS Raspberry Pi » et « DNS LXC newt » (`tofu/pangolin_config/cron_dns.tf` ; alertes ntfy), l'Uptime Kuma de PikaPods ne joignant pas le LAN. La même unité écrit les requêtes et blocages depuis son passage précédent (`blocky_stats.py`, lu sur le port HTTP local de Blocky, qui ne quitte jamais 127.0.0.1) : VictoriaLogs les reçoit par l'agent de journaux, la carte « Blocky » de Homepage les somme sur 24 h.
- **Dehors** : le client Pangolin d'un téléphone peut envoyer son DNS dans le tunnel vers 192.168.1.200 (ressource privée `dns`), réglage à faire dans l'appli.

## D'où vient chaque secret

```mermaid
flowchart TD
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

- **Où** : les deux fichiers SOPS et l'inventaire de rotation vivent dans le dépôt privé `homelab-secrets`, monté en sous-module à `secrets/` ([ADR 0018](adr/0018-secrets-depot-prive.md)) ; la CI le clone avec une clé de déploiement en lecture seule (`HOMELAB_SECRETS_SSH_KEY`).
- **Destinataires age** (`.sops.yaml`, post-quantiques `age1pq1…`) : `perso`, `pro` et `secours` pour les deux fichiers ; `github-actions` pour `secrets/ansible.sops.yaml` seulement (la CI n'a pas les jetons cloud).
- **States OpenTofu** : tous dans le bucket S3 `homelab-tf-state-sylvain` (OVH, `s3.eu-west-par.io.cloud.ovh.net`), tous **chiffrés** (`encryption.tf`, AES-GCM, passphrase `TF_VAR_state_encryption_passphrase` de `secrets/secrets.sops.yaml`), avec un verrou natif (`use_lockfile`) : un seul plan ou apply à la fois par module ([opentofu.md](conventions/opentofu.md)).
  - `pangolin_config` a une passphrase dédiée (`TF_VAR_pangolin_config_state_passphrase`) ; Ansible et la CI la lisent dans `secrets/ansible.sops.yaml`, clé `tofu_state_passphrase`.
  - Ansible lit les sorties de ce state par `tofu output` : un utilisateur S3 dédié (`tofu/s3_state/user_ansible.tf`) n'a le droit que de lire cet objet. Pour cette raison il ne lit ni `data sops_file` ni le state de `tofu/pangolin` (une data source est écrite en entier dans le state) : ses secrets arrivent en variables `TF_VAR_*` que `mise.toml` tire des clés SOPS.
- **Ordre d'application** : `tofu/pangolin` d'abord (`pangolin_config` et `dns` lisent son state), puis `tofu/pangolin_config`, puis les playbooks.

## Ce que déploie la CI, et quand

| Workflow | Quand | Ce qu'il fait |
|---|---|---|
| `lint.yaml` | chaque PR | jobs `Ansible lint` (+ `check_sops_shadowing.py`), `OpenTofu lint`, `CI lint` (zizmor, actionlint, hadolint) ; build de `docs-site/` (`npm run build` : un lien ou une ancre cassés de `docs/` échouent la PR) quand la PR touche `docs/` ou `docs-site/` |
| `test.yaml` | chaque PR (sélection), le lundi et à la main (tout) | scénarios Molecule répartis sur 12 jobs au plus, un job par module Tofu (par fichier de tests pour `pangolin_config`) atteint par la PR (`select_tests.py` ; label `full-tests` : tout), récapitulés dans `Tests` |
| `codeql.yaml` | le lundi, à la main, PR et push sur `main` touchant `.github/scripts/**` | analyse CodeQL (`actions`, `python`) vers l'onglet Security ; la configuration par défaut de GitHub reste désactivée |
| `deploy-docker-app.yaml` | **push sur `main`** touchant `ansible/roles/**`, un des quatre playbooks (`docker.yml`, `pi.yml`, `pangolin.yaml`, `flip.yml`), `host_vars/<hôte>/`, `group_vars/all/**`, `ansible/tasks/**` ou `requirements.yml` ; à la main ; le `schedule` rattrape les runs annulés de nuit | déduit les tags des rôles modifiés (`resolve_docker_tags.py`), monte le tunnel OLM, lance le(s) playbook(s) sur les vrais hôtes |
| Cloudflare Pages | push touchant `docs/` ou `docs-site/` | construit le site `docs.sylvain.cloud` : `main` en production, un aperçu par branche ([docs-site/README.md](../docs-site/README.md)) |

- **`docs/**` et `docs-site/**` ne déploient rien sur un hôte**, pas même via `deploy-docker-app.yaml`.
- **Merger = déployer.** Le ruleset `main` (`tofu/github/ruleset_homelab.tf`) exige une PR et les checks `Ansible lint`, `OpenTofu lint`, `Tests` et `CI lint` ; le rôle admin peut contourner (correctif urgent). Détail (tags dérivés, fenêtre calme 19:00-08:00, ordre des hôtes) : [conventions/ci.md](conventions/ci.md).
- Les secrets du déploiement sont dans l'environnement GitHub `production`, lisible depuis `main` seulement (`tofu/github/environments.tf`).
- La CI ne lance **jamais** `tofu apply` : l'infra et le routage Pangolin s'appliquent à la main.
- **Renovate** : épingle les images par digest, n'ouvre une version tierce que 3 jours après sa publication (`minimumReleaseAge`), ne rebase une PR qu'en cas de conflit. Les digests et correctifs arrivent le lundi avant 9 h en deux PR : « weekly stateless automerged updates » **fusionne seule** (donc déploie : `homepage`, `karakeep-chrome`, `nginx-unprivileged`, `debian` ; hors `flip_planning`, dont le redémarrage emporterait la production ; plus les correctifs des GitHub Actions, jamais un digest seul) et « weekly digest and patch updates », à la main. Les mineures ont une PR par paquet, à la main ; toute majeure (hors nos images) attend une case du Dependency Dashboard (issue #5 ; la MariaDB officielle de Nextcloud n'en voit aucune : elle reste sur la LTS 12.3, son Redis `-bookworm` sur la 8.2). Les digests de `promptoramix` fusionnent sans délai, ceux de `gazette` le lundi matin ; `planning-equipes` ne fusionne plus seul depuis le 30/11/2026 (merge à la main, qui déploie en production). `rclone` n'est pas dans la liste (rôle sur le NAS, que le merge ne déploie pas). Rien de ce qui touche `path_bypass_images.json` ne fusionne seul : relire les sources listées dans `reread` avant le merge. Correctif de sécurité d'image : l'alerte CRITICAL du lundi de `trivy.yaml`, puis un bump à la main. Liste et règles : [conventions/ci.md](conventions/ci.md).

## Les sauvegardes

```mermaid
flowchart TD
  subgraph host["Chaque hôte (docker, pi, pangolin, flip, nas, pve, demo-planning)"]
    timer["borgmatic.timer<br/>01:00"] --> bm["borgmatic (root)<br/>/etc/borgmatic.d/app.yaml"]
    bm -- "dump dans le conteneur" --> db[("Postgres / MariaDB")]
    bm -- "sqlite3 VACUUM INTO / .backup" --> sq["/var/lib/borgmatic-sqlite/app"]
  end
  bm -- "borg sur SSH, port 23<br/>clé /root/.ssh/borgmatic_storage_box_ed25519" --> sub["Sous-compte backup-hôte<br/>voit seulement backup/hôte/"]
  sub --> box[("Storage Box<br/>9 snapshots quotidiens")]
  bm -- "push après succès" --> kuma[Uptime Kuma]
```

Vue par hôte, outil et destination : [carte.md](carte.md#les-sauvegardes). Ce qui survit à la perte de la maison : [matrice-des-donnees.md](matrice-des-donnees.md). Mécanique et rôle du modèle : [backup-restore.md](backup-restore.md).

- **Un dépôt Borg par appli**, chiffré (`repokey-blake2`, passphrase `backup_passphrase`), dans le dossier de son hôte : `backup/<hôte>/<app>`. Rétention : 7 quotidiennes, 4 hebdomadaires, 6 mensuelles, 1 annuelle. Modèle unique, `ansible/roles/borgmatic/templates/app.yaml.j2`, appelé par chaque rôle via `include_role: borgmatic tasks_from=app.yml`.
- **Un sous-compte Storage Box par hôte** (`tofu/pangolin/storage_box_subaccounts.tf`) : un root compromis ne voit pas les dépôts des autres. La clé de root est générée sur l'hôte (rôle `borgmatic`) et autorisée chez son sous-compte par `ansible/backup.yaml`.
- **Snapshots** de la Storage Box (`tofu/pangolin/storage_box.tf`) : 9 automatiques, qu'aucun sous-compte ne peut effacer, le filet si un hôte compromis efface ses dépôts. Ils partiraient avec la box, qui porte donc `delete_protection` (l'API refuse sa suppression tant qu'elle n'est pas levée) en plus du `prevent_destroy` de tofu.
- **Pangolin** a en plus les sauvegardes Hetzner de sa VM (`backups = true`, 7 images quotidiennes) : reprise rapide, même IP et même clé d'hôte ([runbooks/reconstruction-pangolin.md](runbooks/reconstruction-pangolin.md)). Elles partent avec le serveur : Borg reste la copie de référence.
- **Le NAS** (Jellyfin et HolyArrs : configuration, bases SQLite de Jellyfin et de HolyArrs, dernier dump PostgreSQL de MediaManager en pause ; les films et séries ne sont pas dans Borg : `media_cold` les copie chez OVH Cold Archive chaque nuit, avec le reste de `media` sauf `mediamanager/`, [ADR 0043](adr/0043-copie-froide-des-films.md)) : rien ne s'installe sous UGOS, borgmatic tourne dans son image officielle (`borgmatic_install: container`, `host_vars/nas`). `borgmatic.timer` (02:30) lance `docker compose run --rm` par l'enrobage `/volume1/docker/borgmatic/borgmatic` ; configurations et clé sous `/volume1/docker/borgmatic`, montées au même chemin dans le conteneur ; même modèle, sous-compte `backup-nas`.
- **L'hôte Proxmox** sauvegarde en plus la VM docker et le LXC newt entiers (job vzdump de `tofu/proxmox/backup.tf`, 21:00, sur le NFS du NAS). Les 2 et 16 du mois, `vzdump-restore-test.timer` (rôle `vzdump_restore_test`, `pve.yml`) restaure le LXC sur un id jetable, sans réseau, le démarre puis le détruit, et vérifie l'archive entière de la VM ; résultat sur ntfy et au moniteur « Test restauration vzdump ». Chaque matin, `vzdump-freshness.timer` vérifie l'archive de la nuit et pousse au moniteur « Sauvegarde vzdump » (26 h), seule alerte d'un job en échec : [runbooks/test-restauration-vm.md](runbooks/test-restauration-vm.md).
- Restauration : [runbooks/sauvegarde-et-restauration.md](runbooks/sauvegarde-et-restauration.md) et [backup-restore.md](backup-restore.md).

## La supervision (Beszel)

Uptime Kuma dit si une appli répond et si ses sauvegardes passent ; Beszel dit comment vont les hôtes (CPU, mémoire, disques, réseau, conteneurs, S.M.A.R.T.). Un hub (rôle `beszel`, VM docker, `monitoring.sylvain.cloud`) et un agent par hôte (rôle `beszel_agent`), qui ouvre lui-même une WebSocket vers le hub : aucun n'écoute de port. Les alertes partent d'Uptime Kuma, de Beszel et de scripts à minuteur : ntfy, et Telegram pour l'essentiel, sans mail depuis le 29/10/2026, sauf Beszel, qui alerte par e-mail et Telegram (pas par ntfy). Schéma : [carte.md](carte.md#supervision-et-alertes).

Le détail est dans [supervision.md](supervision.md) :

- [alertes et sondes](supervision.md#alertes-et-sondes) : moniteurs Uptime Kuma, cadence des sondes, connexions SSH, ntfy muet, jetons pièges, clé SSH de la CI, alertes sur les journaux, rapports mémoire et coûts ;
- [les agents Beszel](supervision.md#les-agents-beszel) : chemin des agents (Hetzner par Pangolin, LAN par le port publié), authentification, socket Docker, mises à jour des hôtes, seuils d'alerte ;
- [Homepage et ses widgets](supervision.md#homepage-et-ses-widgets) : cartes, risques acceptés, rétablissement du widget Beszel.

## Les journaux (VictoriaLogs)

VictoriaLogs (rôle `victoria_logs`, VM docker, [ADR 0011](adr/0011-journaux-victorialogs.md)) garde tous les journaux de tous les hôtes **30 jours**, interrogés en LogsQL sur `logs.sylvain.cloud/select/vmui/` (SSO Pangolin, puis SSO de vmauth par Pocket ID). Un agent Vector par hôte (`log_agent`) écrit sur le seul chemin `/insert/jsonline` de vmauth ; pas de sauvegarde, les journaux se reproduisent. Comptes, rétention (plafond de 5 Gio), agents par hôte, pertes, poids et retour arrière : [supervision.md](supervision.md#les-journaux-victorialogs).
