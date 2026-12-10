# Bascule de Cospend (Nextcloud) vers Ardoise

Procédure, pas un incident. Elle reprend toutes les dépenses de Cospend dans
Ardoise ([ADR 0041](../adr/0041-ardoise-remplace-cospend.md),
[rôle](../../ansible/roles/ardoise/README.md)) et se rejoue autant de fois
qu'on veut : tant que l'étape 5 n'est pas faite, Cospend reste la référence.

Répétée le 10/12/2026 sur un poste, avec l'export du jour : 13 projets,
2 205 dépenses, soldes identiques à ceux de Cospend. **Jamais jouée sur la VM
docker.**

## Avant

- Le dépôt `ardoise` existe, son image est publique (`tofu/github/README.md`).
- Le rôle est déployé et `tofu/pangolin_config` appliqué :
  `https://ardoise.sylvain.cloud/status.php` répond.
- Chaque personne du foyer est dans le groupe Pocket ID `ardoise`.
- Un clone du dépôt `ardoise` sur le poste (pour ses deux scripts).

## 1. Exporter Cospend (lecture seule)

Sur le poste, depuis le clone d'`ardoise`. L'export contient toutes les
dépenses : dossier privé, à effacer à la fin.

```sh
umask 077
ssh docker 'sh -s' < scripts/export-cospend.sh | python3 scripts/split-export.py export
```

La dernière ligne donne le nombre de lignes par table.

## 2. Importer dans Ardoise

```sh
scp -r export docker:/opt/apps/ardoise/import
ssh docker
systemctl --user stop dc@ardoise
cd /opt/apps/ardoise
docker compose run --rm -v ./import:/import:ro app import-cospend -db /data/ardoise.db /import
systemctl --user start dc@ardoise
rm -rf import
```

La commande affiche une ligne `OK` par projet et finit par « soldes
identiques à Cospend ». Un écart annule l'import : ne pas aller plus loin.
Pour rejouer sur une base déjà remplie : ajouter `-replace` après
`import-cospend` (il remplace les projets, pas les mots de passe d'appli).

## 3. Vérifier

- `https://ardoise.sylvain.cloud` : ses projets, un solde comparé à l'œil avec
  Cospend, les statistiques.
- Sur `/compte`, créer un mot de passe d'appli. Dans MoneyBuster : ajouter un
  compte **par adresse** (pas « via l'appli Nextcloud ») avec
  `https://ardoise.sylvain.cloud`, l'identifiant et ce mot de passe ; ajouter
  une dépense d'essai, la voir sur le web, la supprimer.

Si quelque chose cloche, s'arrêter là : rien n'a changé dans Cospend.

## 4. Le jour J

Prévenir le foyer, puis rejouer les étapes 1 et 2 avec `-replace` pour
reprendre les dernières dépenses.

## 5. Geler Cospend

```sh
ssh docker
docker exec -u abc nextcloud php /app/www/public/occ app:disable cospend
```

Les données de Cospend restent dans la base de Nextcloud ; MoneyBuster ne peut
plus y écrire. Chaque personne crée son mot de passe d'appli sur `/compte` et
change de compte dans MoneyBuster (étape 3).

## 6. Ménage

- Sur le poste : `rm -rf export`.
- Le test de restauration du prochain passage doit trouver `projects` et
  `bills` remplies.
- Dans une PR : retirer les deux chemins de Cospend de
  `local.nextcloud_client_paths` (`website_nextcloud.tf`) et leurs lignes de
  `docs/acces-mobile.md`.

## Retour arrière

Avant l'étape 5 : rien à faire. Après :
`docker exec -u abc nextcloud php /app/www/public/occ app:enable cospend`, remettre le
compte Nextcloud dans MoneyBuster ; les dépenses saisies dans Ardoise entre
temps sont à ressaisir à la main (export CSV de chaque projet).
