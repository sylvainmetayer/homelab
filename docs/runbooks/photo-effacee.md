# Récupérer une photo ou un fichier effacé

Joué le 30/12/2026 pour l'étape 2, sur une photo prise au hasard : extraite de
l'archive de la nuit, identique à l'originale. Le renvoi dans Immich (étape 3)
n'a pas été joué.

## Une photo, effacée depuis moins de 30 jours

Immich garde les photos effacées 30 jours : `https://photos.sylvain.cloud`,
**Corbeille** (dans l'appli : Bibliothèque, puis Corbeille), choisir la photo,
**Restaurer**. Elle revient avec ses albums et ses visages. Rien d'autre à faire.

## Une photo, absente de la corbeille

La sauvegarde du Pi (Borg, chaque nuit à 01:00) garde une archive par jour sur
7 jours, par semaine sur 4 semaines, par mois sur 6 mois, puis une d'un an.
Une photo ajoutée et effacée entre deux archives n'y est pas.

1. **La date de la photo** : les fichiers sont rangés par jour de prise de vue,
   `library/<compte>/<année>/<mois>-<jour>/`.
2. **La sortir de la sauvegarde**, en root sur le Pi (`ssh pi.lan`, puis
   `sudo -i`), dans un dossier à part, sans rien toucher d'Immich :

   ```bash
   borgmatic=/root/.local/bin/borgmatic
   config=/etc/borgmatic.d/immich.yaml
   $borgmatic list -c $config                        # les archives et leurs dates
   # Les fichiers du 31 janvier 2025 (environ 40 s par commande) :
   $borgmatic list -c $config --archive latest --find 'sh:**/2025/01-31/*'
   # Un seul, avec le chemin affiché, sans / au début :
   mkdir -p /home/sylvain/recup
   $borgmatic extract -c $config --archive latest --destination /home/sylvain/recup \
     --path 'opt/apps/immich/library/<compte>/2025/01-31/<fichier>'
   chown -R sylvain: /home/sylvain/recup
   ```

   `latest` est la nuit dernière : pour une photo effacée il y a plus
   longtemps, mettre à la place le nom d'une archive plus ancienne.
3. **La remettre** : la copier sur le poste
   (`scp -r pi.lan:recup ~/Téléchargements/`), puis l'envoyer dans Immich
   (bouton **Téléverser**). Elle garde sa date et son lieu, pas ses albums.
4. **Ménage** : `rm -r /home/sylvain/recup` sur le Pi.

## Un fichier de kDrive

D'abord la corbeille de kDrive, sur le site. Sinon, la copie du NAS garde les
versions remplacées et les fichiers effacés : [kdrive-nas.md](kdrive-nas.md).

## Une appli entière

Base de données, réglages, plusieurs fichiers :
[sauvegarde-et-restauration.md](sauvegarde-et-restauration.md). Le Pi est mort :
[pi-mort.md](pi-mort.md).
