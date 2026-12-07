# 0033. Un PostgreSQL partagé sur la VM docker : pas maintenant

- **Statut** : proposée
- **Date** : 2026-11-10

## Contexte

Étude, aucun changement d'infra. Mesures du 2026-11-10 sur la VM docker (11,7 Gio, 1,4 Gio de swap, 4,7 Gio disponibles), compteurs cgroup. Trois PostgreSQL tournent sur la VM : Jellystat et HealthLog (PG 18.6, sans extension, `shared_buffers` 128 Mio, 3 à 4 connexions) et Dawarich (PostGIS 17, 5,1 Go, à son plafond de 3 Gio de `memory.peak`, page cache compris). Les trois pèsent **129 Mio** d'`anon+swap` en tout : le reste est du page cache, que le noyau partage déjà entre bases. Immich (Pi), MediaManager (NAS) et Flip Planning (flip) ne sont pas concernées.

## Décision

Garder une instance par appli : pas de PostgreSQL partagé. **Statu quo**, à rouvrir si deux autres applis PG 18 sans extension arrivent.

Gain de mutualisation **estimé** (PSS d'une instance au repos, pas mesuré sur une instance fusionnée) : une instance en moins économise 30 à 75 Mio, soit 0,3 à 0,6 % de la RAM pour Jellystat + HealthLog (les seules du même majeur, sans extension) ; au plus ~160 Mio (1,4 %) en y ajoutant Dawarich, après l'avoir passé de PG 17 à 18 avec une image PostGIS 18 (`pg_upgrade`, 5 Go).

## Alternatives écartées

- **Partielle** (Jellystat et HealthLog dans une instance). Rejetée : 30 à 75 Mio ne paient pas ces coûts.
  - Le `pg_stat_statements` et le `shm_size` voulus par HealthLog vaudraient pour les deux.
  - Une saturation de l'un gêne l'autre ; le prochain majeur PostgreSQL leur serait imposé le même jour.
  - Chaque appli est un projet compose avec son `dc@<appli>` : la base commune serait un projet à part, à démarrer avant elles, et son redémarrage coupe tout le monde.
  - `drill-restore-app` recrée et rejoue la base d'une appli dans sa propre instance ; sur une instance commune, il faudrait vérifier qu'il n'écrase pas celle d'une voisine.
  - Un rôle PostgreSQL par base à créer et sauvegarder.
  - Renovate : les images restent épinglées par appli ; une instance commune ferait de chaque majeur une migration de tout le monde (règle « stateful images » de `renovate.json`, déjà manuelle).
- **Complète** : même raisonnement, plus la montée de Dawarich, dont la lecture nocturne (2,9 à 6 Go, resource-limits.md) saturerait le disque lent des voisines. Rejetée.

## Conséquences

- Bon : isolation, restauration par appli et exercice (`drill-restore-app`) inchangés, droits par rôle PostgreSQL inutiles, aucune migration.
- Mauvais : ~30 à 75 Mio de RAM par PostgreSQL de plus, à chaque appli PG 18 nouvelle.
- Levier plus gros, hors sujet : **MariaDB**. Trois instances en 11.8.9 occupent 96 à 146 Mio chacune (`anon+swap`, `innodb_buffer_pool_size` à 256 Mio) ; les fusionner libérerait ~200 Mio (estimé). Nextcloud reste seul (12.3 LTS). Étude séparée si la RAM manque.
- Dawarich est à son plafond de 3 Gio (`memory.peak`, page cache compris) : remesure en cours ailleurs, pas traitée ici.

## Liens

[0023](0023-limites-de-ressources.md), [resource-limits.md](../conventions/resource-limits.md), [reconstruction-vm-docker.md](../runbooks/reconstruction-vm-docker.md), `ansible/roles/borgmatic/README.md`.
