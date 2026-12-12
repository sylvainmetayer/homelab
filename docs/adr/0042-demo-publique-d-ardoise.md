# 0042. Démo publique d'Ardoise sur le serveur de démo, sans compte

- **Statut** : acceptée
- **Date** : 2026-12-12

## Contexte

Ardoise a une appli Android à publier (Google Play, F-Droid) et un dépôt public. Un relecteur de magasin d'applications, ou un curieux, doit pouvoir essayer le serveur et l'appli sans compte du foyer. L'instance du foyer est derrière le SSO, filtrée FR/DE, et porte de vraies dépenses.

## Décision

**Une seconde instance, sur le serveur de démo** (`demo-planning`, ADR 0038), par le même rôle `ardoise` avec `ardoise_demo: true` : `demo-ardoise.sylvain.dev`.

- **Sans compte** : le serveur démarre avec `-dev-user demo`, tout visiteur est le compte `demo`. Rien à saisir, pas de mot de passe affiché.
- **Ouverte à tous les pays, sans SSO** : une règle PASS sur `/*` en priorité 3 (`pangolin_resource_rule.demo_ardoise_worldwide`), comme la démo de Flip Planning. CrowdSec reste devant.
- **Option `-demo` du serveur** (dépôt `ardoise`) : pièces jointes et import de fichier refusés, dépenses répétées non créées, base bornée à 64 Mo (au-delà, lecture seule). Ni ntfy, ni Pocket ID.
- **Remise à zéro chaque heure** : un timer user arrête le serveur, supprime la base et recharge un projet inventé (`files/demo-seed.json` du rôle) par `ardoise import-project`. Ni sauvegarde ni moniteur Backup.
- **Aucune sortie réseau** : le serveur n'appelle personne, le filtre de sortie de l'hôte n'ouvre rien pour lui.

## Alternatives écartées

- **Un compte de démo sur l'instance du foyer** : de vraies dépenses à un mot de passe d'un inconnu, et le filtre FR/DE à lever pour tout le monde.
- **Sur la VM docker, à la maison** : une ressource ouverte au monde n'a rien à faire à côté des données du foyer ; le serveur de démo existe et son filtre de sortie est déjà là.
- **Des comptes affichés sur la page (comme Flip Planning)** : Ardoise n'a pas de formulaire de connexion web, seulement l'en-tête du SSO ; `-dev-user` existe déjà.
- **Remise à zéro toutes les 30 min** : elle déconnecte l'appli Android (les mots de passe d'appli partent avec la base) ; une heure laisse le temps d'un essai.

## Conséquences

- Bon : l'appli et le web s'essaient sans rien demander à personne, sur des données inventées.
- Bon : aucun secret du foyer dans ce conteneur (le jeton ntfy n'y est pas écrit).
- Mauvais : une deuxième ressource ouverte à tous les pays sans SSO. N'importe qui écrit dans la base : la borne de 64 Mo et la remise à zéro sont les seules limites, et ce qu'un visiteur écrit (texte libre) reste visible des autres jusqu'à la remise suivante.
- Mauvais : `ardoise_demo` sur l'instance du foyer ouvrirait ses dépenses ; le rôle le refuse (domaine du foyer, sauvegarde active) et un test Tofu garde chaque cible sur son site.
- Mauvais : coupure de quelques secondes chaque heure, et une appli connectée à la démo doit se reconnecter.

## Liens

- `ansible/roles/ardoise/` (README, « Démonstration publique »), `ansible/demo-planning.yml`, `tofu/pangolin_config/website_demo_ardoise.tf`.
- [0038](0038-demo-planning-publique.md) (le serveur de démo), [0041](0041-ardoise-remplace-cospend.md) (Ardoise).
