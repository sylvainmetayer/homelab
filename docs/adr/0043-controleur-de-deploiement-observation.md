# 0043. Un contrôleur de déploiement à la maison, d'abord en observation

- **Statut** : acceptée pour l'étape 1 (observation) ; étapes 2 et 3 à décider après la mesure
- **Date** : 2026-12-25

## Contexte

Le déploiement au merge ([0024](0024-deploiement-au-merge.md)) tourne chez GitHub, qui détient donc la clé SSH root des hôtes, l'accès au LAN et la clé age qui lit les secrets ([0028](0028-cle-ssh-de-ci-root.md)). Une action ou un paquet piégé dans ce job les lirait. L'idée #1775 proposait de les en sortir.

## Décision

**Un petit LXC Proxmox dédié, `deployer`, qui tire `main` lui-même**, en trois étapes réversibles :

1. **Observer** : lire `main` toutes les 5 minutes, attendre les contrôles GitHub, calculer quoi déployer avec le script déjà utilisé, l'annoncer. Aucune clé, aucun hôte touché, GitHub déploie toujours. C'est la seule étape décidée ici.
2. **Déployer** : une clé neuve, acceptée depuis la seule adresse du contrôleur ; le déploiement GitHub désactivé, ses secrets gardés deux semaines.
3. **Retirer les clés de GitHub** : c'est seulement là que le risque baisse.

On passe à l'étape 2 après deux semaines de réponses identiques à celles de GitHub.

- Machine dédiée : rien d'autre dessus, aucun port ouvert hors SSH.
- La clé de GitHub n'y est pas posée (`setup_refused_key` de `00-setup.yaml`) : sinon GitHub ouvrirait la machine qui doit le remplacer.

## Alternatives écartées

- **Un serveur Hetzner dédié** : marche pendant une coupure à la maison, mais environ 6,60 € par mois et un tunnel de plus vers le LAN.
- **Sur Pangolin, flip ou la VM docker** : exposés, déjà chargés, ou coupés par leur propre mise à jour.
- **Chaque hôte se met à jour seul** : chacun lirait tous les secrets.
- **Un runner GitHub chez nous** : GitHub continue de commander ; déconseillé pour un dépôt public.
- **Un réveil par ntfy** : une télécommande de plus, pour gagner moins de 5 minutes.

## Conséquences

- Bon : 0 €, et l'étape 1 se retire sans trace.
- Mauvais, dès l'étape 2 : plus de bouton « déployer maintenant » sur le téléphone (une commande SSH à la place), et une coupure à la maison suspend les déploiements automatiques, vers Hetzner compris ; le poste sait toujours les faire à la main.
- Mauvais : qui peut fusionner sur `main` peut toujours tout faire installer.
- À surveiller : la mémoire de l'hôte Proxmox (environ 2,9 Go disponibles) ; le LXC est plafonné à 1 Go.

## Liens

- `ansible/roles/deploy_watch/README.md`, `ansible/deployer.yml`, `tofu/proxmox/proxmox_deployer_lxc.tf`.
- [0029](0029-fenetre-de-calme-du-deploiement.md) (la fenêtre de calme, respectée).
