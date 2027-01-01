# Rôle `fraicheur`

[Fraîcheur](https://github.com/sylvainmetayer/fraicheur) (dépôt privé) : prévoit la température de chaque pièce, et dit quand ouvrir ou fermer volets et fenêtres, aérer, baisser le thermostat. Il conseille, il ne commande rien. Un conteneur Go sur la VM docker, `https://maison.sylvain.cloud`.

## Accès

- Derrière le SSO de Pangolin, un seul chemin ouvert, `/c/*` : les boutons des notifications, protégés par le jeton de l'adresse (`local.fraicheur_answer_paths`, [accès mobile](../../../docs/acces-mobile.md)). L'appli croit l'en-tête `Remote-User` et ne distingue pas les personnes : qui entre voit et modifie le même logement. Ouvrir à quelqu'un : le groupe Pocket ID `fraicheur`, rien d'autre.
- Seule avec Newt sur `newt-fraicheur` ([ADR 0045](../../../docs/adr/0045-un-reseau-par-appli-qui-croit-remote-user.md)). Ne jamais y brancher un autre conteneur, ni publier de port.
- `/sante` répond sans compte : c'est la sonde de Pangolin et celle d'Uptime Kuma. 503 si la base n'accepte plus d'écriture ou si plus aucun calcul ne se fait. L'image n'a pas de contrôle interne (`docker ps` dit « Up »).

## Hub Tapo

Le hub H100 (`fraicheur_hub_address`, bail DHCP à réserver dans la box) est lu en local toutes les deux minutes, avec le compte de l'appli Tapo : clés SOPS `fraicheur_tapo_user` et `fraicheur_tapo_password`. Sans elles, l'appli tourne sans sondes. Il garde un jour de relevés : une coupure plus courte se rattrape seule.

S'il refuse après une mise à jour : appli Tapo, Moi → Tapo Lab → « Compatibilité avec des tiers ».

## Notifications

Un message par geste conseillé, sur le topic ntfy `fraicheur` (clé SOPS `ntfy_fraicheur_token`), à ajouter dans l'appli du téléphone. Le toucher ouvre Fraîcheur, derrière le SSO ; « Fait » et « Pas cette fois » répondent sans l'ouvrir ni se connecter (`-ntfy-actions`). Qui a le lien d'une annonce peut la lire et y répondre pendant une semaine ; il est masqué avant l'envoi à VictoriaLogs (`log_agent_redactions`). Rien sur la copie d'exercice, qui ne lit pas le hub non plus.

## Image

Paquet GHCR privé, tiré avec le jeton de la démo Neonova (`neonova_ghcr_token`), comme Popote ([README](../popote/README.md#image) : effet d'un jeton expiré, rotation). Après une fusion dans le dépôt de Fraîcheur, `mise run maj-fraicheur` ouvre la PR du nouveau digest.

## Données

`data/fraicheur.db` (SQLite, WAL) : réglages, mesures, réponses, ce qui est appris. La position et les horaires du foyer y sont. Copiée par Borg chaque nuit (`VACUUM INTO`).

- **Reprendre une autre installation** : Réglages → Export et import. L'import remplace tout et redémarre l'appli ; l'ancienne base reste dans `data/fraicheur.db.avant-import`.
- **Restaurer** : extraire la copie de l'archive et l'importer par la même page. Si l'appli ne démarre plus : `systemctl --user stop dc@fraicheur`, poser la copie en `data/fraicheur.db.import` au nom de l'utilisateur de déploiement, `systemctl --user start dc@fraicheur`.
