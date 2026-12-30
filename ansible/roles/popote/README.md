# Rôle `popote`

[Popote](https://github.com/sylvainmetayer/popote) (dépôt privé) : les repas de la semaine, la liste de courses et les recettes, sur une page installable au téléphone. Un conteneur Go sur la VM docker, `https://popote.sylvain.cloud`.

## Accès

- Derrière le SSO de Pangolin (rôle `popote`, sans membre au départ), aucun chemin ouvert. L'appli croit l'en-tête `Remote-User` et n'accepte que les comptes de `popote_accounts` ; tout autre reçoit 403. Même réserve que Grocy et Ardoise : un conteneur du réseau `newt` pourrait forger cet en-tête.
- Ouvrir à une autre personne : son compte dans `popote_accounts`, et le groupe Pocket ID `popote`.
- `/healthz` répond sans compte : c'est la sonde de Pangolin et celle d'Uptime Kuma.

## Image

Paquet GHCR privé, tiré avec le jeton de la démo Neonova (`neonova_ghcr_token`), rangé dans un `DOCKER_CONFIG` propre à `dc@popote`. Un jeton expiré n'arrête pas Popote tant que son digest ne change pas : l'image déjà là est gardée. Déployer un nouveau digest avec un jeton expiré arrête l'appli (le redémarrage échoue au téléchargement). Rotation : `docs/runbooks/rotation-des-secrets.md#jeton-ghcr-neonova`, puis `ansible-playbook docker.yml --tags popote` (le jeton sert aussi à ce rôle).

Renovate ne voit pas ce paquet : après une fusion dans le dépôt de Popote, relever le digest dans le journal du job `image` de sa CI (« pushing manifest for …:main@sha256:… ») et le mettre dans `templates/compose.yaml`.

## Photos de recettes

Lues par Claude à travers la passerelle IA, avec la clé virtuelle `popote` (`tofu/pangolin_config/ai_gateway.tf`, plafonnée). Le journal de la passerelle garde les photos envoyées 90 jours. Sans clé (copie d'exercice), l'ajout par photo disparaît, le reste marche.

## Données

`data/popote.json` (tout : plats, repas, liste) et `data/photos/`, sauvegardés par Borg chaque nuit. Le fichier est remplacé d'un coup à chaque écriture : pas de dump à faire. Restaurer : arrêter `dc@popote`, remettre `data/`, redémarrer.
