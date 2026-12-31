# Rôle `popote`

[Popote](https://github.com/sylvainmetayer/popote) (dépôt privé) : les repas de la semaine, la liste de courses et les recettes, sur une page installable au téléphone. Un conteneur Go sur la VM docker, `https://popote.sylvain.cloud`.

## Accès

- Derrière le SSO de Pangolin (rôle `popote`, sans membre au départ), un seul chemin ouvert, `/agenda/*.ics` : les repas dans l'agenda du téléphone, protégés par le secret de l'adresse (`local.popote_calendar_paths`). L'appli croit l'en-tête `Remote-User` ; `popote_accounts` vaut `*`, donc toute personne que Pangolin laisse passer entre, et voit et modifie la même liste et les mêmes repas. Cet en-tête n'est cru que s'il vient de Newt (`popote_proxy`), et Popote n'est plus sur le réseau commun `newt` ([ADR 0045](../../../docs/adr/0045-un-reseau-par-appli-qui-croit-remote-user.md)).
- Ouvrir à une autre personne : le groupe Pocket ID `popote`, rien d'autre. La retirer du groupe la ferme à sa prochaine connexion seulement : une session déjà ouverte reste valable, peut-être des semaines. Pour couper tout de suite, retirer aussi son rôle `popote` (ou son compte) dans Pangolin.
- `/healthz` répond sans compte : c'est la sonde de Pangolin et celle d'Uptime Kuma.

## Image

Paquet GHCR privé, tiré avec le jeton de la démo Neonova (`neonova_ghcr_token`), rangé dans un `DOCKER_CONFIG` propre à `dc@popote`. Un jeton expiré n'arrête pas Popote tant que son digest ne change pas : l'image déjà là est gardée. Déployer un nouveau digest avec un jeton expiré arrête l'appli (le redémarrage échoue au téléchargement). Rotation : `docs/runbooks/rotation-des-secrets.md#jeton-ghcr-neonova`, puis `ansible-playbook docker.yml --tags popote` (le jeton sert aussi à ce rôle).

Renovate ne voit pas ce paquet : après une fusion dans le dépôt de Popote, `mise run maj-popote` lit le digest dans le journal du job `image` de sa CI et ouvre la PR ici ([mes-applis.md](../../../docs/mes-applis.md)).

## Photos de recettes

Lues par Claude à travers la passerelle IA, avec la clé virtuelle `popote` (`tofu/pangolin_config/ai_gateway.tf`, plafonnée). Environ 5 000 jetons par lecture, donc une centaine sur les 30 jours glissants du plafond (500 000 jetons, 5 $ au plus) ; au-delà, les pages envoyées à la suite attendent. Le code-barres d'un produit est cherché chez Open Food Facts, qui ne reçoit que le code. Le journal de la passerelle garde les photos envoyées 90 jours. Sans clé (copie d'exercice), l'ajout par photo disparaît, le reste marche.

## Annonce du dîner et API

- À 17 h 30, une notification sur le sujet ntfy `scripts` : le plat du soir, sa durée et sa recette. Rien sans repas prévu, ni sur la copie d'exercice.
- `/api/v1`, avec une clé dérivée (`popote_api_key`) : l'outil « Repas et courses » du chat (rôle `openwebui`) et la carte de la page d'accueil (rôle `homepage`) la joignent par le réseau interne `popote-api`, où l'en-tête `Remote-User` est refusé. Elle lit, et n'écrit que des ajouts à la liste et des repas encore vides. De l'extérieur, elle reste derrière le SSO.

## Météo

« Proposer la semaine » évite les salades par grand froid et les soupes en pleine chaleur. Popote lit toutes les six heures la prévision d'[Open-Meteo](https://open-meteo.com/) (gratuit, sans compte) pour `popote_weather_position` : le centre de la ville, deux décimales au plus (Popote refuse mieux), rien d'autre ne part. Service en panne : la dernière prévision lue sert encore pour les jours qu'elle couvre. Vide, ou redémarré pendant la panne : il propose sans en tenir compte.

## Notifications sur le téléphone

Minuteurs et départs aux courses partent en Web Push, sans passer par ntfy : Popote joint en HTTPS le service du navigateur (Google, Mozilla, Apple, Microsoft), le contenu est chiffré pour le téléphone. Les abonnements et la clé d'envoi sont dans `data/popote.json` : restaurer ce fichier les rend, le perdre oblige chacun à réactiver les notifications. Une copie d'exercice garde les abonnements : ne pas y lancer de minuteur.

## Données

`data/popote.json` (tout : plats, repas, liste) et `data/photos/`, sauvegardés par Borg chaque nuit. Le fichier est remplacé d'un coup à chaque écriture : pas de dump à faire. Restaurer : arrêter `dc@popote`, remettre `data/`, redémarrer.
