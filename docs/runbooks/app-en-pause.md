# Mettre une appli en pause, la reprendre

Procédure, pas un incident. Une appli qu'on n'utilise plus pour l'instant, sans vouloir la supprimer (pour la supprimer : skill `remove-app`). En pause, rien n'est détruit : compose, données, volumes, dépôt borg et ses archives, ressource Pangolin, jetons et moniteurs restent ; plus rien ne tourne ni n'alerte. En pause depuis le 26/12/2026 : Grocy, Homebox, Jellystat et Yamtrack, qui ne servaient pas.

Les exemples disent `<app>` et supposent la voie `host_vars`. Une instance de `flip_planning` la suit par une variable propre, que son entrée de playbook passe à `flip_planning_enabled`.

```mermaid
flowchart TD
    A[Arrêter dc@app si urgent] --> B[PR : les quatre endroits + Renovate]
    B --> C[tofu apply pangolin_config]
    C --> D[Merge : docker.yml entier, borgmatic retiré]
    D --> E[App en pause]
    E -->|reprise| F[PR inverse, tofu apply AVANT le merge]
    F --> G[Merge : dc@app redémarre]
```

## Les quatre endroits

1. `ansible/host_vars/docker/variables.yaml` : `<app>_enabled: false`.
   - `dc@<app>` arrêtée et désactivée, aucun handler de redémarrage ; `/etc/borgmatic.d/<app>.yaml` retiré.
   - Le compose reste templaté.
2. `tofu/pangolin_config/website_<app>.tf` : `enabled = false` dans l'entrée.
   - Ressource Pangolin désactivée, moniteurs « Healthcheck » et « Backup » en pause, sonde Pangolin de ses cibles coupée (`hc_enabled`, `websites.tf`).
3. `tofu/pangolin_config/tests/invariants.tftest.hcl` : `"<app>"` dans la liste des apps en pause (par ordre alphabétique).
   - La liste est écrite en toutes lettres : une pause est une décision.
4. `.github/restore-test/apps.json` : `"paused": true`.
   - Le test de restauration du 1er et du 15 saute l'app ; un run manuel qui la nomme restaure sa dernière archive sans en exiger l'âge.
   - Le scan Trivy saute les images épinglées dans le rôle de l'app et que rien d'autre n'utilise (`trivy_images.py`) ; une image épinglée dans un playbook reste analysée. GitHub laisse ouvertes leurs alertes déjà connues : les fermer à la main (motif « won't fix »). À la reprise, une alerte ainsi fermée le reste : rouvrir celles qui comptent encore.

Hors de ces quatre endroits, `renovate.json` porte une règle « Paused apps » :

- `enabled: false` sur `ansible/roles/<app>/**`, plus une seconde sur l'image de l'app dans `path_bypass_images.json` si elle y figure (Renovate la monterait sinon seule, PR que le test `path_bypasses_follow_their_image` refuse) ;
- la seconde règle n'existe pas aujourd'hui (aucune des quatre n'y figure) : modèle dans l'historique (`git log -S'second rule' -- renovate.json`) ;
- effet : aucune PR de mise à jour pour une appli qui ne tourne pas ;
- la reprise retire les règles dans la même PR ; Renovate propose alors les versions parues entre-temps.

Le `tofu test` de `pangolin_config` exige que `"paused"` d'`apps.json` marque exactement les apps dont le moniteur « Backup » est en pause, et que `<app>_enabled` (`host_vars/docker`) soit égal à `enabled` de l'entrée.

## Mettre en pause

1. Arrêter l'appli sur l'hôte si on n'attend pas le déploiement (VM docker) :
   ```bash
   systemctl --user disable --now dc@<app>
   ```
2. Ouvrir une PR avec les quatre changements ci-dessus. Au merge, `deploy-docker-app` rejoue `docker.yml` en entier (`--tags all`) : un changement de `host_vars/docker` redéploie tout le playbook de l'hôte (`resolve_docker_tags.py`). Unité arrêtée, configuration borgmatic retirée. Pour le vérifier avant le merge :
   ```bash
   ansible-playbook docker.yml --tags <app> --check --diff
   ```
3. `mise run tofu pangolin_config plan` puis `apply` (pas `mise run plan-pangolin`/`apply-pangolin`, qui visent `tofu/pangolin`). Attendu : ressource désactivée, deux moniteurs en pause, sonde de la cible coupée (4 changements en place, aucune destruction). Avant ou après le merge, peu importe ; après, la nuit suivante ne laisse aucun moniteur rouge. Une appli arrêtée avant l'`apply` peut laisser un « Healthcheck » en panne sur Homepage alors que le moniteur est bien en pause : Uptime Kuma garde sa dernière mesure dans `/metrics` jusqu'à son redémarrage (PikaPods).

Le `check "target_health"` du plan signale la cible de l'app en échec tant que la ressource est encore active ; une fois désactivée, il l'ignore (`rules.tf`), et Newt ne la sonde plus du tout.

## Reprendre

1. PR inverse :
   - `<app>_enabled: true` (ou la ligne retirée, c'est le défaut) ;
   - `enabled = false` retiré de `website_<app>.tf` ;
   - l'appli retirée de la liste des apps en pause dans `invariants.tftest.hcl` (liste vide : `length(…) == 0`) ;
   - `"paused": true` retiré d'`apps.json` ;
   - la règle « Paused apps » de `renovate.json` retirée, et sa seconde règle s'il y en a une (ou `<app>` et son image retirés de leurs listes).
2. `tofu apply` dans `tofu/pangolin_config` **avant** le merge : ressource réactivée, moniteurs repris, sonde de la cible rallumée. L'URL de push n'a pas changé.
3. Merge : `deploy-docker-app` rejoue `docker.yml` en entier (changement de `host_vars/docker`). Le rôle redémarre `dc@<app>` et repose la configuration borgmatic (`repo-create` trouve le dépôt existant et passe).
4. Vérifier : `systemctl --user status dc@<app>`, la page de l'app, puis son moniteur « Backup » le lendemain.
5. Le test de restauration suivant exige une archive de moins de 28 h : ne pas reprendre la veille d'un 1er ou d'un 15 sans lancer à la main :
   ```bash
   sudo /root/.local/bin/borgmatic --config /etc/borgmatic.d/<app>.yaml create
   ```

## Pourquoi la configuration borgmatic part

- Le dump PostgreSQL passe par `docker exec` dans le conteneur de la base : arrêté, il échoue chaque nuit et met `borgmatic.service` en échec.
- Sans configuration, borgmatic ne touche plus du tout au dépôt : ni `create`, ni `prune`, ni `check`. Le dépôt `backup/docker/<app>` et ses archives restent tels quels sur la Storage Box.
- Même si `prune` tournait, l'historique ne fondrait pas : `keep_daily: 7` garde la dernière archive de chacun des 7 derniers jours **qui ont une archive**, pas des 7 derniers jours du calendrier (idem pour `keep_weekly`/`monthly`/`yearly`). Un dépôt qui ne reçoit plus rien garde indéfiniment ses archives.

## Une autre appli

Le même interrupteur se pose dans son rôle, sur le modèle de `roles/flip_planning` :

- `<app>_enabled` en défaut ;
- état de l'unité qui en dépend ;
- configuration borgmatic retirée (`file: state=absent`) quand il est faux ;
- handler `when: <app>_enabled` ;
- un `side_effect.yml` Molecule qui passe par les deux états.

Pour un rôle appliqué plusieurs fois, le modèle est `roles/flip_planning` (paramètre de rôle, notification retenue).
