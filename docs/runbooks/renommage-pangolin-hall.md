# Renommer le tableau de bord Pangolin en hall.sylvain.cloud

Le renommage est fait : le tableau de bord est sur `hall.sylvain.cloud`.
Restent le retour arrière (utile si la redirection ou la connexion pose
problème) et « La suite » (retirer l'ancien nom).

`pangolin.sylvain.cloud` devient `hall.sylvain.cloud`
pour le **tableau de bord** (pages, connexion, lien de retour de Pocket ID).
`pangolin-api.sylvain.cloud` ne change pas. L'**ancien nom reste servi** jusqu'à
son retrait (« La suite » ; plus aucun Newt ne s'en sert), et pour le
SSH (`ssh sylvain@pangolin.sylvain.cloud`, `ansible/known_hosts`, CI).

Ce qui a été éprouvé sur un banc (podman, mêmes images que le rôle, Newt 1.20.0)
et ce qui ne l'a pas été : voir [README du rôle](../../ansible/roles/pangolin/README.md), section « Renommage du tableau de bord ».
Non éprouvés : un vrai navigateur (cookie, boucle de connexion), un aller-retour
complet avec le vrai Pocket ID, OLM (runners CI), le Newt Windows de la famille,
la durée réelle de la coupure.

## Retour arrière

Par **SSH direct sur la VM** (`ssh sylvain@pangolin.sylvain.cloud`, clé et IP
publique, le mur SSO n'y est pour rien) ; console Hetzner si le SSH ne répond pas.

- **Propre** (un déploiement du rôle `pangolin`, qui recrée toute la pile :
  tous les accès publics, tableau de bord compris, coupés le temps que Pangolin
  redevienne sain ; les Newt se reconnectent seuls, environ 30 s après).
  **D'abord ramener les clients sur l'ancien nom**, sinon le garde-fou du rôle
  refuse et ceux restés sur hall perdent leur serveur : dans la PR,
  `newt_endpoint` à `https://pangolin.sylvain.cloud` et `pangolin-endpoint` de
  même dans `deploy-docker-app.yaml` ; avant le merge, à la main, les playbooks
  que la CI ne lance jamais (`lxc.yml`, par lequel la CI joint la maison,
  `nas.yml`, `demo-planning.yml`, et `pc-support.yml -K` si le PC a migré).
  Un PC de la famille installé depuis est sur hall, hors du garde-fou :
  repasser son endpoint sur l'ancien nom avant le merge, tant que la prise en
  main à distance marche encore (`/etc/newt/env` sous Linux, `config.json` de
  Newt sous Windows, puis redémarrer le service).
  Puis PR de revert de celle du renommage (ou, dans
  `host_vars/pangolin/variables.yaml`, `pangolin_dashboard_url` de nouveau
  `pangolin.…`, `pangolin_dashboard_legacy_url: ""`, `pangolin_gerbil_endpoint`
  retiré), merge, `workflow_dispatch` si on est hors fenêtre. Le moniteur et le
  lanceur Pocket ID suivent par un `apply` du revert.
- **Urgence à la main** (le revert propre suit, sinon le prochain déploiement
  remet hall) : `sudo` sur la VM, dans `/opt/pangolin/config/config.yml`,
  `app.dashboard_url` à `https://pangolin.sylvain.cloud` et `server.cors.origins`
  à cette seule adresse, puis `sudo systemctl restart pangolin`. Les Newt se
  reconnectent seuls.
- **Seule la redirection pose problème** : dans
  `/opt/pangolin/config/traefik/dynamic_config.yml`, retirer le routeur
  `legacy-dashboard-router` (Traefik relit le fichier sans redémarrage ; un
  fichier invalide est refusé en entier, certificats compris : regex en guillemets
  simples). Sans ce routeur, la connexion boucle de nouveau sur l'ancien nom :
  n'ouvrir les pages que par hall, le revert propre est le vrai correctif. Vider `pangolin_dashboard_legacy_url` n'est **pas** le bon geste :
  le rôle refuse tant que `pangolin_gerbil_endpoint` vise l'ancien nom.
- Pocket ID : rien à défaire, les deux URL de retour y restent. Les sessions
  ouvertes sous hall ne servent plus sur l'ancien nom (cookie d'un autre
  domaine) : tout le monde se reconnecte, rien d'autre ne se perd.


## Vérifier (après un retour arrière, puis après chaque étape de « La suite »)

- `ssh sylvain@pangolin.sylvain.cloud` puis `cd /opt/pangolin && docker compose ps` : pangolin healthy, gerbil et traefik Up ([pangolin-injoignable.md](pangolin-injoignable.md) sinon).
- `curl -sSI https://hall.sylvain.cloud | head -1` répond (certificat joker) ; `curl -sSI https://pangolin.sylvain.cloud/ | head -3` : `302` vers hall ; `curl -sSI https://pangolin.sylvain.cloud/api/v1/` : réponse de l'API, pas de redirection.
- Connexion de Sylvain **par passkey** sur `https://hall.sylvain.cloud` (navigateur propre), puis une ressource protégée (redirigée vers `hall…/auth/resource/…`).
- Un Newt de **chaque site** en ligne (docker, pi, LXC, flip, NAS si l'un en a un), les ressources privées (`docker-apps.internal`), les moniteurs Uptime Kuma d'applis au vert.
- Le déploiement a fini vert, plays `pangolin` puis `flip` compris : la CI joint encore l'hôte (SSH `pangolin.sylvain.cloud`) et le tunnel OLM.

## La suite (autres PR, au calme)

1. Clients vers hall : **fait**. Les Newt des
   hôtes y sont (`newt_endpoint`, `ansible/group_vars/all/variables.yml`), le
   tunnel OLM de la CI aussi (`deploy-docker-app.yaml` ; `ansible_host` et
   ProxyJump du SSH peuvent garder l'ancien nom), et le Newt du PC
   (`pc-support.yml -K`). Les fiches de support à distance de la famille
   donnent hall : aucun de ces PC n'est encore installé (relevé le 29/12/2026 :
   `pc-papa` n'a jamais eu de contact), rien à refaire sur place.
   **Relevé le 01/01/2027** sur huit jours de journal Traefik de l'ancien nom :
   plus aucun Newt ni tunnel de la CI depuis le 28/12. Restent l'appli Pangolin
   du téléphone (dernier passage le 29/12), la commande `pangolin` du PC
   (`~/.config/pangolin/accounts.json`, inutilisée depuis octobre) et la sonde
   `pangolin_dashboard_legacy_api`. Le reste est du balayage d'Internet, renvoyé
   par le 302. Les deux clients se reconnectent à la main sur
   `https://hall.sylvain.cloud` : **à faire avant l'étape 2**, sinon ils perdent
   l'API au retrait.
2. Première PR, `pangolin_gerbil_endpoint` vers hall
   (`ansible/host_vars/pangolin/variables.yaml`) et l'assertion du `tofu test`
   qui lit cette ligne (`tests/invariants.tftest.hcl`). Le merge redéploie
   `pangolin.yaml` et recrée la pile : environ une minute sans accès publics.
   Vérifier ensuite que chaque site Newt est en ligne.
3. Seconde PR, **une fois la première déployée et vérifiée** : retirer l'ancien
   nom. Le rôle `pangolin` refuse de tourner (avant ses écritures) si l'endpoint
   WireGuard ou `newt_endpoint` vise un nom qu'il ne sert plus, d'où cet ordre.
   - `pangolin_dashboard_legacy_url` à `""` (même fichier), et les assertions de
     `ansible/molecule/pangolin/verify.yml` qui attendent les deux noms ;
   - le moniteur `pangolin_dashboard_legacy_api`, à reporter sur
     `https://hall.sylvain.cloud/api/v1/` (seul moniteur d'`api-router`, que
     l'alerte 5xx exclut) ;
   - la seconde URL de `callback_urls` et `pangolin_dashboard_legacy_host`
     (`pocket_id.tf`), avec leurs assertions dans `invariants.tftest.hcl`.

   L'`apply` de `tofu/pangolin_config` passe **avant** le merge : la sonde doit
   avoir quitté l'ancien nom quand il cesse de répondre, sinon elle alerte.
   Le nom `pangolin.` reste résolu par l'enregistrement joker de
   `tofu/dns/pangolin.tf` : rien à changer pour le SSH, `known_hosts`, la CI et
   `mise run ssh-audit`.
4. `tofu/pangolin` : `terraform.tfvars` `dashboard_url` vaut déjà `hall.sylvain.cloud`
   (donné au `templatefile` du cloud-init `user_data.yaml`, qui ne la lit pas ;
   `user_data` est dans `ignore_changes`) : aucun remplacement de VM.
