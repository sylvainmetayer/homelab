# Homelab

La documentation du dépôt [homelab](https://github.com/sylvainmetayer/homelab),
publiée depuis son dossier `docs/` à chaque merge sur `main`.

- **Une question de tous les jours** : [Je veux…](exploitation.md), une réponse en
  deux lignes et le lien vers le détail (déployer, applis, secrets, sauvegardes).
- **Mes propres applis** : [modifier, tester, installer, revenir en
  arrière](mes-applis.md) (Popote, Fraîcheur, Ardoise, Gazette, Promptoramix, Flip Planning).
- **Un incident en cours** : [runbooks](runbooks/README.md), un fichier par
  panne (symptôme, diagnostic, réparation, vérification).
- **La carte** : les [schémas](carte.md), l'[architecture](architecture.md), la
  [supervision et les journaux](supervision.md), les [applications](apps.md) et
  leur hôte.
- **Les hôtes** : [hôtes, coûts et capacité](hotes-et-capacite.md) (type, coût,
  sauvegarde, où ça coince, quoi couper, Storage Box à 80 %).
- **Aussi** : la [matrice des données](matrice-des-donnees.md), le [stockage sur le NAS](stockage-nas.md), les
  [sauvegardes et restaurations](backup-restore.md), l'[accès mobile](acces-mobile.md),
  les [médias](media.md), le [login unifié des applis](login-unifie-applis.md) et
  [créer son compte](creer-son-compte.md).
- **Ce qui expire et ce qui revient** : le [calendrier](calendrier.md) (tâches
  automatiques, corvées périodiques, échéances datées, comptes fournisseurs).
- **Le pourquoi des choix** : les [décisions d'architecture](adr/README.md).
- **Les règles du dépôt** : les conventions (Ansible, CI, secrets, tests...),
  dans le menu.
- **Après un merge** : [ce que fait un merge](ce-que-fait-un-merge.md) (ce qui
  se déploie, la fenêtre de calme, Renovate, `actions.lock`).

Ce site est servi par Cloudflare Pages, hors du homelab : il reste lisible
quand Pangolin ou la maison sont tombés. Le même contenu se lit aussi sur
GitHub, dans le dossier
[`docs/`](https://github.com/sylvainmetayer/homelab/tree/main/docs), ou dans
un clone local.
