# 0023. Limites : mémoire mesurée sur chaque service, pas de quota CPU hors traitements par lots

- **Statut** : acceptée
- **Date** : 2026-09-05 (doctrine), 2026-10-29 (recalage), 2026-10-31 (Immich, Pangolin)

## Contexte

La VM docker a 3 cœurs et 12 Gio. Des plafonds `cpus:` et `mem_limit` posés le 2026-08-29 déclaraient une semaine plus tard 24,5 vCPU et 23 Gio pour 3,5 % de CPU et 5 Gio de RSS mesurés ; gramps bouclait en OOM, des bases touchaient leur plafond (cache évincé, disque sollicité), des services monothread étaient freinés.

## Décision

- **`mem_limit` sur chaque service** (hors worker `compose/immich`, lancé sur un poste), à environ 2× le pic (`memory.peak`).
- **`mem_reservation`** environ égale au pic sur les bases et ce qui touche son plafond.
- **Pas de `cpus:`**, sauf les traitements par lots (OCR, conversion, workers, crawl, sauvegarde, transferts) :
  `cpus: 2.00` + `cpu_shares: 512` ; chacun laisse un cœur au reste et cède sous contention.
- Vérifier le nombre de workers par défaut d'une image contre son plafond.

## Alternatives écartées

- **Quotas CPU partout** : un quota sous
  un cœur freine un pic monothread même sur un hôte au repos.
- **Plafonds serrés** : un conteneur à son plafond n'est pas toujours tué (gramps
  l'était) : il perd son cache et sollicite le disque, le goulot de cette VM.
- **Aucune limite** : pas un choix, rien ne l'imposait avant l'incident d'août 2026 qui a déclenché les limites.

## Conséquences

- Les plafonds suivent les mesures : recalage #991, limites manquantes d'Immich et
  de Pangolin posées par #1038 ; relevé hebdomadaire par `mem_report`.
- Une limite peut manquer sans que Compose le voie : conteneurs du Pi créés
  avant l'activation du contrôleur mémoire, recréés le 2026-11-03 (QG homelab).

## Liens

Commit `4cef7c44` ; [resource-limits.md](../conventions/resource-limits.md), `ansible/roles/mem_report/README.md`.
