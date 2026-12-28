# Ce que fait un merge

Page de routine : ce qui part sur quel hôte quand je merge une PR sur `main`, ce qui ne part pas, et quoi faire quand quelque chose rougit. Chaque section commence par la réponse. Le détail et les cas limites sont dans la référence, écrite pour les agents, [conventions/ci.md](conventions/ci.md) ; les décisions sont dans les ADR [0024](adr/0024-deploiement-au-merge.md) (déploiement au merge), [0029](adr/0029-fenetre-de-calme-du-deploiement.md) (fenêtre de calme) et [0036](adr/0036-verrou-des-actions-github.md) (verrou des actions).

## Je merge une PR : qu'est-ce qui part, sur quel hôte, et quand

**Un merge sur `main` qui touche un chemin déployé lance `deploy-docker-app`, qui déploie sur les vrais hôtes (docker, pi, pangolin, flip) les tags que `resolve_docker_tags.py` déduit des fichiers modifiés.** Rien d'autre ne déploie : les modules Tofu, les playbooks lancés à la main et le sous-module `secrets/` restent à faire à la main.

Les chemins qui lancent le workflow : `ansible/roles/**`, les playbooks `docker.yml`, `pi.yml`, `pangolin.yaml`, `flip.yml`, `ansible/host_vars/<hôte>/` de ces quatre hôtes, `ansible/group_vars/all/**`, `ansible/tasks/**` et `ansible/requirements.yml`. Le détail de ce qui est déployé :

| Fichier modifié | Ce qui part |
|---|---|
| `ansible/roles/<rôle>/**` (sauf son `README.md`) | les tags du rôle, dans chaque playbook qui l'applique : un changement de `borgmatic` ou de `security` part donc sur plusieurs hôtes |
| un playbook d'hôte | les entrées `roles:` ajoutées ou modifiées (leurs `vars:`, leurs tags), comparées en YAML avec la base ; un commentaire ou une entrée retirée ne déploie rien ; tout autre changement (`pre_tasks`, `tasks`, clés du play, entrée sans tag, base illisible) rejoue le playbook entier |
| `ansible/host_vars/<hôte>/` | le playbook entier de cet hôte (on ne sait pas quel rôle lit quelle variable ; un run idempotent ne redémarre rien) |
| `ansible/group_vars/all/**`, `ansible/tasks/**`, `ansible/requirements.yml` | les quatre playbooks, entiers : lourd, mais rien n'est perdu |

Un rôle déployé sur plusieurs hôtes part sur chacun. Les hôtes se déploient dans cet ordre : docker et pi ensemble, puis pangolin, puis flip, seuls et à la suite (`pangolin` est le serveur du tunnel OLM et le rebond de flip, rien ne tourne en parallèle avec lui). Un hôte en échec n'empêche pas les suivants ; tant qu'il reste en panne, chaque run le retente et reste rouge.

Quand : tout de suite entre 08:00 et 19:00 (Paris), sinon le lendemain à 08:00, voir [la fenêtre de calme](#la-fenetre-de-calme-1900-0800).

Avant de merger une PR qui touche un rôle, je sais ce qu'elle déploie : la sortie de l'étape `Resolve ansible tags` d'un run précédent montre le format (`Resolved: …`), et `ansible-playbook <playbook> --tags <tag> --check --diff` donne l'effet réel sans rien changer. Référence : [Deploy on merge](conventions/ci.md#deploy-on-merge-deploy-docker-appyaml).

## Ce qui ne déploie rien

**Un merge qui ne touche aucun chemin déployé, ou dont les fichiers n'ont aucun effet sur un hôte, ne déploie rien.** Deux cas à distinguer : le workflow ne démarre pas, ou il démarre et finit vert avec « No matching role changed ».

- **Ne démarrent pas le workflow** : `docs/**` et `docs-site/**` (le site docs.sylvain.cloud est construit par Cloudflare Pages, pas par Ansible), les modules `tofu/**`, `.github/**`, un bump du sous-module `secrets/`, `ansible.cfg`, `known_hosts`, `inventory/`, `ansible/mise.toml`, `molecule/`, `uv.lock`.
- **Démarrent puis ne déploient rien (run vert)** :
  - **Une PR qui ne touche que `ansible/roles/papra/README.md`** (ou le `README.md` de n'importe quel rôle) : le chemin `ansible/roles/**` lance le workflow, mais le script ignore les `README.md` de rôle (jamais lus par Ansible). Résultat : un run vert, aucun hôte touché.
  - Un playbook dont seuls les commentaires ou la mise en forme changent, ou dont une entrée de rôle est retirée.
  - Un rôle absent des quatre playbooks de la CI, parce qu'il vit dans un playbook lancé à la main (avis `deployed by hand only` dans `Resolve ansible tags`) : voir [la section suivante](#les-playbooks-jamais-lances-par-la-ci).
- **Cas piège** : le revert d'un changement de playbook qu'un run rouge avait appliqué à moitié est comparé au net depuis la base, donc ne déploie rien : le rejouer à la main.

Un rôle ou un playbook modifié ne veut donc pas dire « déployé » : le journal du run, étape `Resolve ansible tags`, le dit. Référence : [Deploy on merge](conventions/ci.md#deploy-on-merge-deploy-docker-appyaml), [le runbook](runbooks/deploiement-ci-casse.md) (« No matching role changed »).

## Les playbooks jamais lancés par la CI

**`nas.yml`, `pve.yml`, `lxc.yml`, `pc-support.yml`, `demo-planning.yml` et `00-setup.yaml` ne sont jamais lancés par la CI : je les joue à la main depuis `ansible/`.** La CI n'a pas les clés du NAS ni de l'hôte Proxmox, le LXC Newt porte son propre accès au LAN, et la démo publique et la station de travail sont volontairement manuelles.

Conséquence : un merge qui change un rôle de ces playbooks (`jellyfin`, `mediamanager`, `kdrive_sync`…) finit vert sans rien déployer. Rien ne le rappelle : je lance `ansible-playbook <playbook> --tags <rôle> --check --diff`, puis sans `--check`. Pas de `-i` (l'inventaire est dans `ansible.cfg`). Détail : [conventions/ansible.md](conventions/ansible.md).

## La fenêtre de calme (19:00-08:00)

**Un déploiement automatique (push ou `schedule`) qui démarre entre 19:00 et 08:00, heure de Paris, tous les jours week-end compris, est annulé ; le premier run d'une fenêtre ouverte déploie tout ce qui s'est accumulé.** Un merge du soir, Renovate compris, se déploie donc à 08:00.

Pourquoi annulé et pas sauté : le premier job `window` fait `gh run cancel`. Un job `deploy` simplement sauté laisserait le run vert, donc « dernier run réussi », donc base du suivant : ses commits seraient perdus. Un run annulé n'est jamais une base, le suivant redéploie depuis le dernier vrai succès. C'est ce qui rend la fenêtre sans risque, mais aussi ce qui fait que la croix grise « cancelled » du soir est normale.

Pourquoi les crons `0 6,7,9 * * *` (UTC) : 08:00 Paris tombe à 06:00 UTC l'été et à 07:00 UTC l'hiver, et GitHub ne gère pas l'heure d'été. Un cron sur les deux heures couvre toute l'année ; l'autre des deux tombe à 09:00 Paris et ne trouve rien à déployer. 09:00 UTC est un filet si GitHub retarde ou saute un `schedule` (jamais garanti à la minute). Chaque matin, trois runs de rattrapage, presque tous vides.

Les détails qui servent :

- L'heure est jugée au **démarrage du run**, pas au push : un run en file qui démarre à 19:05 est annulé, un run démarré à 18:59 va au bout.
- Rien le matin ? GitHub a pu retarder ou sauter le `schedule` (et il coupe les schedules d'un dépôt public après 60 jours sans activité : un push ou un déclenchement manuel les ravive). Je lance [un déclenchement manuel](#declencher-un-deploiement-a-la-main) sans tags.
- Renovate n'en souffre pas : ses PR fusionnent à toute heure, le déploiement attend le matin.

Références : [ADR 0029](adr/0029-fenetre-de-calme-du-deploiement.md), [Quiet window](conventions/ci.md#quiet-window-adr-0029).

## À partir de quel commit les fichiers modifiés sont comparés

**Le diff part de la tête du dernier run réussi de type push ou schedule sur `main`, pas du commit précédent du push.** Les runs sont sérialisés (`concurrency`, car le tunnel OLM refuse deux connexions) et GitHub ne garde qu'un seul run en attente : un troisième push annule le run en attente.

Ce choix a des effets utiles :

- le run suivant rattrape un run annulé (fenêtre de calme, file) ou rouge : un run qui échoue à mi-chemin est rejoué entier, les rôles étant idempotents ;
- un déclenchement manuel (`workflow_dispatch`) ne compte jamais comme base : il peut ne déployer qu'une partie de `main` ;
- relancer un vieux run (commit antérieur à la base) ne déploie rien : il reviendrait en arrière ;
- une erreur de l'API fait échouer le run au lieu de ne déployer que le push ;
- les fichiers sont ceux de chaque commit de la plage, plus le diff net.

Référence : [Which base the changed files are diffed from](conventions/ci.md#which-base-the-changed-files-are-diffed-from).

## Déclencher un déploiement à la main

**`gh workflow run deploy-docker-app.yaml` : sans `tags`, il rattrape `main` comme le `schedule` du matin ; avec `tags`, il force ces tags et saute la détection. Dans les deux cas, il part tout de suite, fenêtre de calme ou non.**

```bash
# rattraper main (ne fait rien si tout est déjà déployé)
gh workflow run deploy-docker-app.yaml
# forcer un rôle sur un seul playbook
gh workflow run deploy-docker-app.yaml -f playbook=docker -f tags=rss
```

- `playbook` : `all`, `docker`, `pi`, `pangolin` ou `flip`. Avec `tags` et `all`, les tags sont essayés sur les quatre playbooks (un tag sans tâche ne fait rien). Sans `tags`, `playbook` restreint le rattrapage.
- Le déclenchement manuel ne devient jamais la base du suivant : le prochain run de push ou de schedule rattrape quand même.
- CI en panne : `ansible-playbook <playbook> --tags <tag>` depuis le poste, après un `--check --diff`.

Référence : [runbook](runbooks/deploiement-ci-casse.md#relancer-un-deploiement-sans-nouveau-commit).

## Renovate : ce qui fusionne seul, ce qui attend, une mise à jour qui casse

**Renovate ne fusionne seul que ce qui est sans état et sans risque (`renovate.json`) ; tout le reste m'attend. Chaque fusion automatique suit les règles d'un merge normal : elle déploie ce que touchent ses fichiers, à la prochaine fenêtre ouverte (l'image `debian` de Molecule ne déploie rien).**

Fusionnent seuls, une fois les quatre checks requis verts (`Ansible lint`, `OpenTofu lint`, `Tests`, `CI lint`) :

- notre image `promptoramix` (sauf le jeudi de 00:00 à 12:00, vague du tournoi) ;
- notre image `gazette`, le lundi matin seulement ;
- la PR du lundi « weekly stateless automerged updates » : digests et correctifs d'une **liste blanche** d'images sans état (homepage, karakeep-chrome, nginx-unprivileged, debian) et les **correctifs** (pas les digests) des GitHub Actions.

Attendent mon merge : tout le reste, dont les images de base de données, les apps qui migrent leurs données, Traefik, les groupes de rôles, les mineures (une PR par paquet, le lundi), les majeures (aucune PR avant de cocher la case du Dependency Dashboard). **`planning-equipes` ne fusionne plus seul** : l'automerge est en pause depuis le 30/11, chaque version attend un merge à la main, qui la met en production. Toute mise à jour tierce attend aussi 3 jours après sa sortie. Une branche ne fusionne seule que si toutes ses mises à jour le peuvent.

**Pourquoi rclone n'est jamais dans la liste blanche.** Son seul rôle (`kdrive_sync`) est sur le NAS, dont le playbook est joué à la main : le merge ne déploierait rien, et la mise à jour atteindrait le NAS sans que personne la lise, au prochain `nas.yml`. Même logique pour ce qui n'y est jamais : tout `flip_planning` (son redémarrage emporterait la production et sa base), les digests d'actions GitHub (un digest nouveau sous un tag inchangé est un tag déplacé, et une action tourne à côté des secrets de production), et les images de `path_bypass_images.json` (leurs chemins publics se relisent à la main).

**Une mise à jour fusionnée seule a cassé une appli :**

1. Molecule ne tire aucune image : le déploiement reste vert si l'image démarre puis plante, seul le moniteur Uptime Kuma passe DOWN ; une image introuvable rend le déploiement rouge.
2. Revenir au digest précédent par une PR de revert (`git revert`), **et dans la même PR retirer l'image de la liste blanche** : sinon Renovate repropose le même digest le lundi suivant et le refusionne.
3. Une montée qui migre des données (base, schéma) ne se défait pas par le revert : restaurer aussi les données.

Procédure complète : [runbook](runbooks/deploiement-ci-casse.md) (« Revenir en arrière sur une PR qui casse »). Référence : [Renovate](conventions/ci.md#renovate) ([ce qui fusionne seul](conventions/ci.md#what-automerges), [ce qui reste manuel](conventions/ci.md#what-stays-manual)). Pour une appli en pause, Renovate ne propose rien : [app-en-pause.md](runbooks/app-en-pause.md).

## Un check est rouge : lequel bloque le merge

**Le ruleset de `main` exige une PR et quatre checks : `Ansible lint`, `OpenTofu lint`, `Tests` et `CI lint`. Les autres jobs, dont `Mitogen strategy`, ne bloquent pas.** Le rôle admin peut contourner le ruleset (urgence : [runbook](runbooks/deploiement-ci-casse.md#urgence)).

| Check | Requis | Si rouge |
|---|---|---|
| `Ansible lint`, `OpenTofu lint`, `CI lint` | oui | je corrige : le merge est bloqué |
| `Tests` | oui | idem ; vert quand les matrices sont vides (docs seules) |
| `Mitogen strategy` | **non** | ne bloque pas le merge, mais je le lis avant de merger : un bump d'`ansible` ou de `mitogen` rouge ici casserait tous les déploiements |

Les checks tournent sur toute PR, docs comprises : aucun `paths-ignore`, un check requis qui ne démarre pas attendrait pour toujours. Sur une PR, `Tests` ne lance que les suites que les fichiers modifiés atteignent ; la matrice complète tourne le lundi à 03:30 UTC, ou avec le label `full-tests`. Références : [Lint](conventions/ci.md#lint-lintyaml), [Mitogen strategy](conventions/ci.md#mitogen-strategy-job), [Tests](conventions/ci.md#tests-testyaml-and-molecule-imageyaml).

## `actions.lock`

**Chaque `uses:` des workflows est épinglé par SHA et recensé dans `.github/workflows/actions.lock` ; quand j'ajoute un workflow ou que je change un `uses:`, je régénère le verrou à la main, puis je lis le diff.** Le runner relit le verrou au démarrage du job et refuse une action sans entrée, un commit disparu de l'historique amont ou un dépôt remplacé. Renovate régénère le verrou lui-même sur ses PR ; un verrou en retard met `CI lint` en rouge et l'automerge attend.

Ajouter un workflow avec une nouvelle action :

1. mettre le `uses:` avec son SHA et sa version en commentaire, comme les autres ;
2. `gh extension install github/gh-actions-lock --pin v0.5.1` (la version de `GH_ACTIONS_LOCK_VERSION` dans `lint.yaml`), une fois ;
3. `gh actions-lock --ignore-local-actions --no-narrow` à la racine du dépôt ;
4. lire le diff de `actions.lock` : chaque entrée doit être `owner/repo@<sha du uses:>`, une action nouvelle ou un SHA changé est le seul changement acceptable.

`--no-narrow` garde le verrou indexé par SHA, comme les workflows. L'avertissement « pinned to a bare SHA without a tag ref » est attendu. Jamais d'édition à la main, jamais de suppression du fichier pour faire taire une erreur, jamais `--accept-moved`.

**`CI lint` échoue à `--verify` avec `tag-commit-mismatch`** (ou `unreachable-pin`, `repo-replaced`) : ce n'est pas un verrou en retard, c'est ce que le verrou sert à détecter : un tag amont a été déplacé, un historique réécrit ou un dépôt remplacé. Je ne régénère **pas**. Je lis d'abord l'historique amont, je restaure `actions.lock` depuis `origin/main` et je garde l'ancien SHA tant que le nouveau commit n'est pas compris. En revanche `not-pinned`, `ref-changed`, `stale` disent que le verrou est en retard : régénérer ; `reachability-unknown` : GitHub n'a pas répondu, relancer.

Références : [Actions lock](conventions/ci.md#actions-lock-adr-0036), [ADR 0036](adr/0036-verrou-des-actions-github.md).

## Après le merge de `pangolin_config` : le plan et l'apply

**Un merge qui touche `tofu/pangolin_config` ne déploie rien : la ressource Pangolin ne change que quand quelqu'un lance `tofu apply`, et c'est moi qui l'applique, sauf délégation dans la session.** Le module pilote l'instance Pangolin et Uptime Kuma en direct : un apply change tout de suite qui accède à quoi.

La marche, via le skill `pangolin-config-plan` :

1. un worktree sur `origin/main` (jamais sur la branche de la PR : l'état S3 est partagé, un apply depuis une branche garde des ressources que `main` ne déclare pas, et le plan suivant les détruirait) ;
2. `mise run tofu pangolin_config plan`, puis lire : un plan vide ou seulement des créations `uptimekuma_*` plus le compteur `terraform_data.access_inventory` sont les seuls cas délégués à un agent ; tout le reste (modification, destruction, remplacement, règle, rôle, SSO) m'attend ;
3. appliquer le fichier de plan lu, pas un `apply -auto-approve` ; le plan de contrôle qui suit doit sortir en code `0`.

Pièges : un « No changes » ne prouve rien pour un attribut optionnel et calculé non déclaré (deux pannes), `-target` applique aussi les dépendances, une destruction « absente de la configuration » est d'abord un checkout périmé. Un nouveau moniteur de push reste rouge jusqu'à ce que le rôle qui pousse soit déployé (merge, ou playbook à la main pour `nas.yml`/`pve.yml`/`lxc.yml`), car Ansible lit les sorties du module à chaque déploiement.

Écart à connaître : le skill dit de n'appliquer que ce qui est sur `origin/main` (donc après le merge), alors que [app-en-pause.md](runbooks/app-en-pause.md) demande, pour **reprendre** une appli, un `tofu apply` **avant** le merge (pour que la ressource soit active quand `dc@` redémarre). La reprise d'une appli est l'exception.

Références : le skill `pangolin-config-plan` (`.claude/skills/`), `AGENTS.md` (règles dures), `tofu/pangolin_config/README.md`.

## Le run est rouge ou l'appli est tombée

Le point d'entrée est [deploiement-ci-casse.md](runbooks/deploiement-ci-casse.md) : quelle étape a échoué et pourquoi, annuler une PR (un revert de tous ses commits, la PR fusionne en rebase), relancer sans commit, déployer depuis le poste, refaire les secrets de la CI. Un run « cancelled » après le job `window` n'est pas une panne.
