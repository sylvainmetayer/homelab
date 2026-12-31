# Mes applis : modifier, tester, installer, revenir en arrière

Les programmes écrits pour ce homelab ont tous la même vie : une PR dans leur dépôt, une image construite à la fusion, son digest dans le homelab, et c'est la fusion dans le homelab qui installe. Cette page suffit pour le faire sans aide. Le détail de chaque appli est dans le `README.md` de son dépôt et de son rôle.

## Où est quoi

| Appli | Dépôt | Digest, dans `ansible/roles/` | Hôte et tag | Qui propose le nouveau digest |
|---|---|---|---|---|
| Popote | `popote` (privé) | `popote/templates/compose.yaml` | `docker.yml --tags popote` | `mise run maj-popote` |
| Fraîcheur | `fraicheur` (privé) | `fraicheur/templates/compose.yaml` | `docker.yml --tags fraicheur` | `mise run maj-fraicheur` |
| Ardoise | `ardoise` | `ardoise/templates/compose.yaml` | `docker.yml --tags ardoise` | Renovate, fusion à la main |
| Gazette | `gazette` (privé, image publique) | `immich/templates/compose.yaml` | `pi.yml --tags immich` | Renovate, fusion automatique le lundi matin |
| Promptoramix | `linkx` | `promptoramix/templates/compose.yaml` | `flip.yml --tags promptoramix` | Renovate, fusion automatique |
| Flip Planning | `planning-equipes` | `flip_planning/defaults/main.yml` (`flip_planning_image_release`) | `flip.yml --tags flip_planning` | Renovate à chaque version publiée, fusion à la main |

Les démos publiques d'Ardoise et de Flip Planning ne suivent pas : `ansible-playbook demo-planning.yml --tags demo_planning,demo_ardoise`, à la main, hors des minutes 0 et 30 (remise à zéro).

## 1. Modifier et tester

Une branche, jamais `main`. Dans le dépôt de l'appli :

| Appli | Essayer sur le poste | Tests |
|---|---|---|
| Popote | `go run . -essai` | `go vet ./... && go test ./...`, puis `essais/lancer.sh` (vrai navigateur) |
| Ardoise | `go run . serve -db /tmp/essai.db -addr 127.0.0.1:8080 -dev-user moi` | `go vet ./... && go test ./...`, puis `cd a11y && npm ci && npm run essais` (vrai navigateur) |
| Gazette | `GAZETTE_DEMO=1 go test -run TestDemo -timeout 0` | `go test ./... && node --test static.test.mjs` |
| Promptoramix | `README.md`, « Commandes » | `cargo test` |
| Flip Planning | `./mvnw quarkus:dev` | laisser la CI les jouer : la suite complète dépasse la mémoire du poste |

Pousser la branche, ouvrir la PR, attendre que tout soit vert, fusionner. Rien n'est encore installé.

## 2. Installer

1. **Le nouveau digest arrive dans le homelab.** Renovate ouvre la PR, sauf pour Popote et Fraîcheur : `mise run maj-popote` ou `mise run maj-fraicheur` la prépare (elle ne fait rien s'il n'y a rien de neuf). Flip Planning n'a de nouveau digest qu'après `gh release create vX.Y.Z`.
2. **Copier les données si l'appli en a** : l'ancienne image ne sait pas toujours relire ce que la nouvelle a écrit.

   ```bash
   # sur la VM docker, en root
   cp -n /opt/apps/popote/data/popote.json /root/popote-avant-$(date +%F).json
   sqlite3 /opt/apps/ardoise/data/ardoise.db ".backup /root/ardoise-avant-$(date +%F).db"
   ```

   Flip Planning : sur flip, un run de sauvegarde, qui contient le dump PostgreSQL (`sudo /root/.local/bin/borgmatic --config /etc/borgmatic.d/flip_planning.yaml --verbosity 1`). Noter le nom de l'archive : pour [restaurer](runbooks/sauvegarde-et-restauration.md#restaurer-une-appli), la prendre à la place de `latest`. Gazette et Promptoramix n'ont rien à garder.
3. **Fusionner la PR du homelab.** Entre 08:00 et 19:00 elle s'installe seule ; le soir, elle attend 08:00, ou part tout de suite avec `ansible-playbook docker.yml --tags popote` depuis `ansible/`, `main` à jour.

## 3. Vérifier

L'appli s'ouvre, et son moniteur Uptime Kuma reste vert cinq minutes. Sinon, sur l'hôte :

```bash
docker ps --filter name=popote          # « healthy » pour Popote, « Up » pour Ardoise (pas de contrôle dans l'image)
docker logs --tail 50 popote
```

## 4. Revenir en arrière

1. `git revert` du commit de digest dans le homelab, PR, fusion : l'ancienne image revient ([revenir en arrière sur une PR](runbooks/deploiement-ci-casse.md#revenir-en-arriere-sur-une-pr-qui-casse)). Gazette et Promptoramix : dans la même PR, passer leur règle de `renovate.json` à `"automerge": false`, sinon Renovate refusionne le même digest.
2. Si l'ancienne image refuse les données, sur la VM docker en tant que `sylvain` (pas root : l'unité est la sienne) : arrêter l'appli (`systemctl --user stop dc@popote`), remettre la copie de l'étape 2 en gardant propriétaire et droits (`sudo cat /root/popote-avant-….json > /opt/apps/popote/data/popote.json`), relancer (`systemctl --user start dc@popote`). Ce qui a été saisi depuis la copie est perdu.

   Ardoise, en plus : retirer `ardoise.db-wal` et `ardoise.db-shm` pendant l'arrêt, avant de remettre la copie. Laissés là, ils seraient rejoués dessus.
3. Corriger dans le dépôt de l'appli, et recommencer à l'étape 1 (puis remettre l'`automerge` retiré).

## L'appli Android d'Ardoise

Elle a sa propre vie : une étiquette `android-vX.Y.Z` sur `main` la publie sur GitHub **et** sur Google Play, pour tout le monde. Avant : `versionName` et un `versionCode` plus grand dans `android/app/build.gradle.kts`, et une note de version par langue dans `android/fastlane/metadata/android/`. Une version publiée ne se retire pas : on en publie une autre.
