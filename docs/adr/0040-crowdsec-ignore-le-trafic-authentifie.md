# 0040. CrowdSec ignore ce qui a passé le SSO de Pangolin

- **Statut** : acceptée
- **Date** : 2026-12-09

## Contexte

CrowdSec lit le journal de Traefik sur Pangolin et bannit une IP pour quatre heures sur un comportement de robot. Le 09/12/2026, il a banni deux personnes du foyer en navigation normale : une galerie Guestroll en 4G (75 miniatures), puis Sylvain au bureau, par FreshRSS (94 icônes de flux) puis Karakeep (pages de tags, de listes, aperçus). Une fois banni, les 403 du bouncer nourrissent `http-probing` et le bannissement repart.

Le rejeu des huit jours de journaux dans une copie locale de CrowdSec, sans l'exemption de la maison, montre le même risque sur Immich (visages, miniatures, frise), Immich Power Tools, Immich Selfie Timelapse (une série de 404 sur des miniatures absentes, qui a déjà banni le téléphone de Sylvain le 04/12), Dawarich. Seule l'IP de la maison, en liste blanche, le cache. Ajouter les chemins un à un ne suit pas : chaque app ou page nouvelle en demande un.

## Décision

**Une requête qui a atteint l'app d'une ressource derrière le SSO ne nourrit aucun scénario**, quel que soit son statut. Le journal de Traefik le dit : `OriginStatus` > 0 seulement si la requête a passé les middlewares, donc le badger de Pangolin (session, jeton d'accès, IP de la maison). Une requête sans session reçoit la redirection vers le mur ou un 403 de Pangolin, `OriginStatus` 0 : elle compte comme avant.

Exceptions, qui comptent toujours :

- les chemins ouverts à tous (ACCEPT de `local.path_bypasses`) ; on les cherche n'importe où dans le chemin et sans casse, pour qu'un `..`, un `//` ou une majuscule normalisés par Pangolin ne les cachent pas ;
- tout chemin hors caractères simples (`%`, `\`, `..`, `//`, `/./`).

La liste des hôtes et de leurs chemins ouverts vient de Tofu (sortie `crowdsec_sso_hosts` de `tofu/pangolin_config`) et part dans `homelab-whitelist.yaml` par le rôle `pangolin`.

Les fonctions publiques qui chargent des dizaines d'URL d'un coup (galerie des invités Guestroll, partages Nextcloud, TREK, Dawarich, listes Karakeep, médias OpenPost) restent dans `pangolin_crowdsec_quiet_paths`, limitées aux réponses réussies.

## Conséquences

- Un compte du foyer compromis n'est plus freiné par CrowdSec sur les apps : la session est déjà la barrière. AppSec (détection seule) voit toujours le contenu des requêtes.
- Un hôte ou un chemin ouvert ajouté n'est couvert qu'après l'apply de `tofu/pangolin_config` puis un run du rôle `pangolin`. Entre les deux, un nouveau chemin ouvert est exempté à tort : l'apply et le run se suivent.
- Pocket ID (`id.sylvain.cloud`) n'est pas une ressource Pangolin : ses appels d'API en série (OpenTofu depuis hors de la maison) restent comptés.

## Options écartées

- **Chemins un à un** : fragile, chaque nouvelle page bannit quelqu'un avant d'être ajoutée.
- **Relever les seuils** de `http-crawl-non_statics` : aveugle aussi aux robots.
- **Mettre en liste blanche l'IP du bureau** : partagée par tous les clients de Zscaler.
