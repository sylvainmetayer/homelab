# ardoise

Ardoise (`ardoise.sylvain.cloud`) : les dépenses partagées du foyer, serveur Go
maison ([sylvainmetayer/ardoise](https://github.com/sylvainmetayer/ardoise),
AGPL-3.0) qui remplace Cospend de Nextcloud et répond à son API, pour que
l'appli Android MoneyBuster continue de marcher ([ADR 0041](../../../docs/adr/0041-ardoise-remplace-cospend.md)).
Un conteneur, une base SQLite (`data/ardoise.db`), sur la VM docker.

## Qui entre, et par où

| Qui | Chemin | Ce qui protège |
|---|---|---|
| Le foyer, navigateur (et la connexion web de MoneyBuster, `/index.php/login/flow`, qui crée un mot de passe d'appli) | tout le site | SSO de Pangolin (groupe Pocket ID `ardoise`), puis l'en-tête `Remote-User` : pas de formulaire de connexion |
| MoneyBuster | `/status.php`, `/ocs/v2.php/cloud/capabilities`, `/ocs/v2.php/apps/cospend/*`, `/index.php/apps/cospend/api/ping`, `/index.php/avatar/*` (Ardoise répond 404 : sans ce chemin, MoneyBuster reçoit la page de connexion et plante), sans SSO | identifiant et mot de passe d'appli (créé sur `/compte`, stocké haché) ; 10 essais faux bloquent l'adresse dix minutes |
| Un invité | `/i/<jeton>` et `/static/*`, sans SSO | le jeton du lien (128 bits), créé dans les réglages d'un projet, un par personne, en lecture ou en saisie, retirable |
| Un invité dans MoneyBuster (QR code ou lien `cospend://` des réglages du projet) | `/index.php/apps/cospend/api/projects/*`, `/index.php/apps/cospend/apiv2/projects/*/bills`, sans SSO | le même jeton, dans le chemin : masqué avant l'envoi à VictoriaLogs (`log_agent_redactions`), le journal d'accès de Traefik sur la VM Pangolin le garde 7 jours ; saisie de dépenses au plus |
| L'appli Android d'Ardoise (le serveur est prêt, l'appli reste à écrire : [issue 5](https://github.com/sylvainmetayer/ardoise/issues/5)) | `/api/v1/*`, sans SSO | un jeton `Bearer` : mot de passe d'appli, ou jeton d'un lien d'invité sans mot de passe (saisie au plus) ; mêmes essais limités. Pour l'obtenir par Pocket ID : client public `ardoise-android` (PKCE, groupe `ardoise`), code échangé par Ardoise sur `/api/v1/auth/oidc`, qui rend un mot de passe d'appli visible et retirable sur `/compte` |

Les chemins sans SSO sont dans `tofu/pangolin_config/website_ardoise.tf` ; une
nouvelle route sans compte dans le code d'Ardoise s'y ajoute à la main.

Le compte d'une personne est son nom d'utilisateur Pocket ID, qui est aussi son
identifiant Nextcloud : l'import de Cospend garde les projets et les partages de
chacun. Un compte apparaît dans les partages dès sa première visite.

Réserve, comme pour Grocy : tout conteneur du réseau `newt` atteint Ardoise
sans passer par Pangolin et peut écrire `Remote-User` lui-même.

## Connexion de l'appli par Pocket ID

`-oidc-issuer` et `-oidc-client-id` viennent des sorties de
`tofu/pangolin_config` (`pocket_id_issuer`, `pocket_id_ardoise_android_client_id`)
et ne sont posées que si les deux existent : rien avant l'apply du module, rien
sur la copie d'exercice (`terraform_outputs` vide). Ordre à la première mise en
place : apply de `pangolin_config` (le client et la règle `/api/v1/*`), puis
`ansible-playbook docker.yml --tags ardoise` pour que le rôle lise la sortie.
`GET /api/v1/auth` dit alors `oidc` avec l'émetteur et le client ; `"oidc":null`
veut dire que le rôle n'a pas été rejoué depuis l'apply.

## Secours

Pas de compte local ni de mot de passe web. Si Pangolin ou Pocket ID sont en
panne, MoneyBuster et les liens d'invité ne marchent pas non plus (ils passent
par Pangolin) ; les données restent dans `data/ardoise.db`, lisible avec
`sqlite3`. Créer un mot de passe d'appli sans le web :

```sh
cd /opt/apps/ardoise
docker compose exec app /ardoise app-password -db /data/ardoise.db <compte> <appareil>
```

## Notifications ntfy

Un seul sujet pour tous les projets : `https://ntfy.sylvain.cloud/ardoise`
(`-ntfy-url` est l'adresse complète d'un sujet, `notify.go`/`web2.go` y font un
POST sans rien y ajouter). Le producteur `ardoise` du rôle `ntfy`
(`ntfy_publishers`) lui donne un jeton en écriture seule ; Ardoise l'envoie en
`Authorization: Bearer` (`ARDOISE_NTFY_TOKEN`, `.env`).

Coupées tant que la clé SOPS `ntfy_ardoise_token` n'existe pas : `ardoise_ntfy_url`
ne prend sa valeur que si le jeton est là, sinon aucun `-ntfy-url` n'est posé.
Seul le compte ntfy `sylvain` lit le sujet : les autres personnes du foyer ne
reçoivent rien tant qu'elles n'ont pas de compte lecteur. La copie d'exercice
n'a ni l'option ni le jeton.
La même clé est lue par le rôle `ntfy` (VM Pangolin) : la poser, puis déployer
`pangolin.yaml --tags ntfy` avant `docker.yml --tags ardoise`. Chaque projet
choisit ensuite dans ses réglages (case « Prévenir par ntfy », réservée à
l'administrateur du projet). Le message (« X a ajouté une dépense dans
<projet> », lien vers le projet) ne porte ni montant ni libellé. La copie
d'exercice (`drill_mode`) n'envoie jamais rien.

## Sauvegarde

Modèle borgmatic partagé : `data/` et une copie de `ardoise.db` par
`VACUUM INTO` (la base est en WAL, sa copie vivante est exclue). Le test
de restauration attend des lignes dans `projects` et `bills` : il échoue tant
que les données de Cospend ne sont pas importées.

## Opérations d'Actual Budget, à trier

Une opération d'Actual dont la note contient `#ardoise` attend ensuite dans le
projet, « N opérations à trier ». Rien n'est ajouté sans case cochée ; décochée,
elle ne revient pas. `ardoise-actual.timer` lance l'image `ardoise-actual`
(`outils/actual` du dépôt Ardoise) toutes les heures à la minute 20.

- **Clés SOPS** : `actual_budget_api_key` (clé d'API du budget),
  `actual_budget_sync_id`, `actual_budget_encryption_password` (seulement si le
  budget est chiffré), `actual_ardoise_token` (mot de passe d'appli du compte
  qui trie) et `actual_ardoise_project`. Sans la première, rien n'est installé.
- **Version** : Actual est chez PikaPods, qui le met à jour seul ; une image plus
  ancienne que lui refuse d'ouvrir le budget. Renovate suit la bibliothèque dans
  le dépôt Ardoise, puis l'image ici.
- **Isolement** : son propre réseau, jamais `newt` ; le budget n'est que dans son
  `/tmp`, en mémoire.
- **À la main** : `systemctl --user start ardoise-actual`, puis
  `journalctl --user -u ardoise-actual -n 20` (des nombres, aucun libellé).

## Démonstration publique

`demo-ardoise.sylvain.dev`, sur le serveur de démo (`ansible/demo-planning.yml`,
à la main, `--tags demo_ardoise`), [ADR 0042](../../../docs/adr/0042-demo-publique-d-ardoise.md).
Le même rôle avec `ardoise_demo: true`, passé dans l'entrée de rôle du playbook :

- **Personne ne s'authentifie** : le serveur démarre avec `-dev-user demo`, tout
  visiteur est le compte `demo`. Pangolin l'ouvre à tous les pays sans SSO
  (`website_demo_ardoise.tf`). **Jamais sur l'instance du foyer** : le rôle
  refuse `ardoise_demo` avec le domaine du foyer ou avec la sauvegarde.
- **Option `-demo` du serveur** : un bandeau dit sur chaque page que les
  données sont inventées et effacées ; pièces jointes et import de fichier
  refusés et non proposés,
  dépenses répétées non créées, base bornée à 64 Mo (au-delà, lecture seule
  jusqu'à la remise à zéro). Ni ntfy (le jeton n'est pas écrit dans `.env`),
  ni Pocket ID, ni sauvegarde.
- **Remise à zéro** : `ardoise-demo-reset.timer` (unité user, `ardoise_demo_reset_schedule`,
  chaque heure) arrête le serveur, supprime la base et recharge
  `files/demo-seed.json` (un projet inventé, en anglais, ses dates ramenées au
  jour de la remise) par `ardoise import-project`, dans une base neuve échangée
  avec l'ancienne : un import qui échoue laisse la démo telle quelle, et
  l'unité en échec (`systemctl --user status ardoise-demo-reset`). Une remise
  réussie pousse le moniteur Uptime Kuma « Reset Demo Ardoise »
  (`uptime_cron_demo_ardoise_reset_url`) : sans push pendant trois heures et
  quart, il alerte.
  Coupure de quelques secondes. Elle retire aussi les mots de passe d'appli :
  une appli Android connectée à la démo revient à l'écran de connexion.
  À la main : `systemctl --user start ardoise-demo-reset`.
- **Appli Android** : adresse du serveur `https://demo-ardoise.sylvain.dev`,
  mot de passe d'appli créé depuis « Mon compte » de la démo.

Changer le jeu de données : exporter un projet (JSON) depuis une instance
d'essai, remplacer `files/demo-seed.json`, garder `"user_id": "demo"` sur un
membre pour que le visiteur ait un solde à lui.

## Image

`ghcr.io/sylvainmetayer/ardoise:main`, publiée par la CI du dépôt à chaque
poussée sur `main` ; Renovate épingle le digest et le monte, la fusion déploie.
L'image n'a pas de shell : pas de `docker exec sh`, seulement `/ardoise <commande>`.

## Bascule depuis Cospend

[docs/runbooks/bascule-cospend-ardoise.md](../../../docs/runbooks/bascule-cospend-ardoise.md).
