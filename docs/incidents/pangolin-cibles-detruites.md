# Pangolin : les cibles de Flip Planning détruites

## Symptôme

Les **cibles** (targets) de la ressource Flip Planning ont été **détruites**
(`AGENTS.md`, règle « Pangolin provider » : « two outages: flip-planning's
targets destroyed… »). Ce qui les a détruites : une mise à jour de `pangolin_resource.flip_planning`
dont l'`apply` a échoué sur l'aller-retour des listes d'en-têtes
(`hc_headers = []`, que le fournisseur ne sait pas relire, commit `eeb7252f`),
après avoir détruit les trois cibles (commit `16224d96` : « restoring what the
failed apply destroyed », tous deux du 30/08/2026, juste après minuit). La durée de la
coupure et l'heure de l'`apply` : à confirmer, le dépôt ne les donne pas. Les
cibles ont été recréées par le plan qui a suivi ; aucune autre ressource n'est
citée comme touchée.

## Cause

Le mécanisme est dans le message du commit `16224d96` : cinq attributs
`optional+computed` non déclarés (`ssl`, `enabled`, `block_access`,
`email_whitelist_enabled`, `sticky_session`) se planifiaient « ~ false ->
(known after apply) » à chaque mise à jour, ce qui a mis la ressource dans le
plan, où la mise à jour a échoué sur les en-têtes en laissant les trois cibles
détruites. Ce ne sont donc pas ces attributs qui les ont détruites, mais l'`apply`
échoué qu'ils ont provoqué. C'est la classe de panne que `AGENTS.md` range avec l'autre : des attributs
`optional+computed` non déclarés veulent dire « accepter ce que l'API
contient », ils apparaissent « (known after apply) » à chaque mise à jour, et
un plan ne peut jamais contredire le serveur (`resource_defaults.tf`). Les cinq
attributs de `pangolin_resource` épinglés depuis : `ssl`, `enabled`,
`block_access`, `email_whitelist_enabled`, `sticky_session`.

## Ce qui a manqué

- Un plan qui dit « No changes » **quelle que soit la valeur réelle** : rien
  ne signalait la dérive tant que rien ne mettait ces ressources à jour
  (`resource_defaults.tf`).
- Une règle écrite : `AGENTS.md` la donne comme tirée de deux pannes (celle-ci
  et [la suivante](pangolin-cibles-sans-sonde-503.md)) ; le commentaire de
  `maintenance.tf` (« cost two outages ») date du 31/08/2026 (commit
  `0b7560e3`) ; « two outages » est dans `AGENTS.md` depuis le 29/10/2026
  (commit `61213535`, l'index).

## Action

- Toute valeur `optional+computed` est déclarée (règle d'`AGENTS.md`).
  `pangolin_resource` lit ses valeurs dans `local.resource_pins`
  (`resource_defaults.tf`, valeurs relevées par l'API le 2026-08-31, identiques
  sur les seize ressources gérées).
- Ce qui reste non épinglé (`tls_server_name`, `maintenance_estimated_time`) a
  sa raison écrite à côté : un null ne s'épingle pas.
- Détail et exceptions : [tofu/pangolin_config/README.md](../../tofu/pangolin_config/README.md).

Vérifié le 2026-12-07 : `resource_pins` en place ; le chiffre « seize ressources » et les valeurs du 2026-08-31 ne se revérifient pas.

Sources : `AGENTS.md` ; `tofu/pangolin_config/resource_defaults.tf` ;
`tofu/pangolin_config/maintenance.tf` (« cost two outages »).
