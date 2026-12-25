# Bascule de Cospend (Nextcloud) vers Ardoise

Procédure, pas un incident. Elle reprend toutes les dépenses de Cospend dans
Ardoise ([ADR 0041](../adr/0041-ardoise-remplace-cospend.md),
[rôle](../../ansible/roles/ardoise/README.md)) et se rejoue autant de fois
qu'on veut : tant que l'étape 5 n'est pas faite, Cospend reste la référence.

Répétée le 10/12/2026 sur un poste, avec l'export du jour : 13 projets,
2 205 dépenses, soldes identiques à ceux de Cospend. Répétée le 25/12/2026 sur
la VM docker, dans une Ardoise jetable coupée du réseau : 13 projets,
2 217 dépenses (dont 57 à la corbeille), soldes identiques, `-replace` compris,
2 s en tout. La vraie Ardoise n'a pas été touchée.

## Avant

- Le dépôt `ardoise` existe, son image est publique (`tofu/github/README.md`).
- Le rôle est déployé et `tofu/pangolin_config` appliqué :
  `https://ardoise.sylvain.cloud/status.php` répond.
- Chaque personne du foyer est dans le groupe Pocket ID `ardoise`.
- Un clone du dépôt `ardoise` sur le poste (pour ses deux scripts).
- La VM docker répond en SSH : `sylvain@192.168.1.216` à la maison. Dehors,
  client Pangolin lancé, remplacer l'adresse par `docker-apps.internal` dans
  les commandes `ssh` et `scp` ci-dessous.

## 1. Exporter Cospend (lecture seule)

Sur le poste, depuis le clone d'`ardoise`. L'export contient toutes les
dépenses : dossier privé, à effacer à la fin.

```sh
umask 077
ssh sylvain@192.168.1.216 'sh -s' < scripts/export-cospend.sh | python3 scripts/split-export.py export
```

La dernière ligne donne le nombre de lignes par table.

## 2. Importer dans Ardoise

Si `/opt/apps/ardoise/import` existe déjà (reste d'un essai interrompu), le
supprimer d'abord : `scp -r` y rangerait `export` dedans.

```sh
scp -r export sylvain@192.168.1.216:/opt/apps/ardoise/import
ssh sylvain@192.168.1.216
systemctl --user stop dc@ardoise
cd /opt/apps/ardoise
docker compose run --rm -v ./import:/import:ro app import-cospend -db /data/ardoise.db /import
systemctl --user start dc@ardoise
rm -rf import
```

La commande affiche une ligne `OK` par projet et finit par « soldes
identiques à Cospend ». Un écart annule l'import : relancer
`systemctl --user start dc@ardoise` (la commande qui échoue ne le fait pas),
puis ne pas aller plus loin.
Pour rejouer sur une base déjà remplie : ajouter `-replace` après
`import-cospend`. Il garde les mots de passe d'appli et **remplace tous les
projets** : tout ce qui a été fait dans Ardoise depuis l'import précédent est
perdu, soit les dépenses saisies dans Ardoise, les pièces jointes (lignes et
fichiers de `data/pieces`), les plafonds par catégorie, les liens d'invité, les
rappels de remboursement et le journal.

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

Avant de rejouer, sauver ce qui n'existe que dans Ardoise (voir l'étape 2) :

- Une dépense d'essai saisie dans Ardoise et pas dans Cospend : la ressaisir
  dans Cospend avant l'export, ou après le jour J.
- Les plafonds : les noter (réglages du projet, section « Suivi ») et les
  remettre après. L'export JSON d'un projet les contient, mais son import crée
  un projet **en plus**, pas une fusion : il ne sert pas ici.
- Les pièces jointes : les télécharger, elles ne sont dans aucun export.
- Les liens d'invité : les recréer après, leurs adresses changent.

Le plus simple reste de ne rien régler dans Ardoise avant le jour J.

## 5. Geler Cospend

```sh
ssh sylvain@192.168.1.216
docker exec -u abc nextcloud php /app/www/public/occ app:disable cospend
```

Les données de Cospend restent dans la base de Nextcloud ; MoneyBuster ne peut
plus y écrire. Chaque personne crée son mot de passe d'appli sur `/compte` et
change de compte dans MoneyBuster (étape 3).

## 6. Ménage

- Sur le poste : `rm -rf export`.
- Le test de restauration du prochain passage doit trouver `projects` et
  `bills` remplies.
- Les pièces jointes vivent dans `/opt/apps/ardoise/data/pieces`, dans la même
  sauvegarde Borg que la base. Un dossier `pieces/orphelins` qui apparaît
  contient des fichiers sans dépense, rangés au démarrage : à vider à la main
  après un coup d'œil.
- Dans une PR : retirer les deux chemins de Cospend de
  `local.nextcloud_client_paths` (`website_nextcloud.tf`) et leurs lignes de
  `docs/acces-mobile.md`.

## Retour arrière

Avant l'étape 5 : rien à faire. Après :
`docker exec -u abc nextcloud php /app/www/public/occ app:enable cospend`, remettre le
compte Nextcloud dans MoneyBuster ; les dépenses saisies dans Ardoise entre
temps sont à ressaisir à la main (export CSV de chaque projet ; les pièces
jointes sont à télécharger une à une).
