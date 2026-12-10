# ardoise

Ardoise (`ardoise.sylvain.cloud`) : les dépenses partagées du foyer, serveur Go
maison ([sylvainmetayer/ardoise](https://github.com/sylvainmetayer/ardoise),
AGPL-3.0) qui remplace Cospend de Nextcloud et répond à son API, pour que
l'appli Android MoneyBuster continue de marcher ([ADR 0041](../../../docs/adr/0041-ardoise-remplace-cospend.md)).
Un conteneur, une base SQLite (`data/ardoise.db`), sur la VM docker.

## Qui entre, et par où

| Qui | Chemin | Ce qui protège |
|---|---|---|
| Le foyer, navigateur | tout le site | SSO de Pangolin (groupe Pocket ID `ardoise`), puis l'en-tête `Remote-User` : pas de formulaire de connexion |
| MoneyBuster | `/status.php`, `/ocs/v2.php/cloud/capabilities`, `/ocs/v2.php/apps/cospend/*`, `/index.php/apps/cospend/api/ping`, sans SSO | identifiant et mot de passe d'appli (créé sur `/compte`, stocké haché) ; 5 essais faux bloquent l'adresse dix minutes |
| Un invité | `/i/<jeton>` et `/static/*`, sans SSO | le jeton du lien (128 bits), créé dans les réglages d'un projet, un par personne, en lecture ou en saisie, retirable |

Les chemins sans SSO sont dans `tofu/pangolin_config/website_ardoise.tf` ; une
nouvelle route sans compte dans le code d'Ardoise s'y ajoute à la main.

Le compte d'une personne est son nom d'utilisateur Pocket ID, qui est aussi son
identifiant Nextcloud : l'import de Cospend garde les projets et les partages de
chacun. Un compte apparaît dans les partages dès sa première visite.

Réserve, comme pour Grocy : tout conteneur du réseau `newt` atteint Ardoise
sans passer par Pangolin et peut écrire `Remote-User` lui-même.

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

Coupées par défaut. Pour les activer : créer le sujet et un jeton de
publication dans ntfy (rôle `ntfy`), poser `ardoise_ntfy_url` (adresse complète
du sujet) dans `host_vars/docker` et la clé SOPS `ardoise_ntfy_publish_token`
(avec son entrée dans `secrets/secrets-rotation.yaml`). Chaque projet choisit
ensuite dans ses réglages. Le message ne porte ni montant ni libellé. La copie
d'exercice (`drill_mode`) n'envoie jamais rien.

## Sauvegarde

Modèle borgmatic partagé : `data/` et une copie de `ardoise.db` par
`sqlite3 .backup` (la base est en WAL, sa copie vivante est exclue). Le test
de restauration attend des lignes dans `projects` et `bills` : il échoue tant
que les données de Cospend ne sont pas importées.

## Image

`ghcr.io/sylvainmetayer/ardoise:main`, publiée par la CI du dépôt à chaque
poussée sur `main` ; Renovate épingle le digest et le monte, la fusion déploie.
L'image n'a pas de shell : pas de `docker exec sh`, seulement `/ardoise <commande>`.

## Bascule depuis Cospend

[docs/runbooks/bascule-cospend-ardoise.md](../../../docs/runbooks/bascule-cospend-ardoise.md).
