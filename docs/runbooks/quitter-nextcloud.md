# Quitter Nextcloud

Procédure, pas un incident. Nextcloud rend encore quatre services ; chacun part
de son côté, puis l'appli s'arrête. Rien n'est supprimé avant la dernière étape.

| Service | Remplaçant | Prêt ? |
|---|---|---|
| Agendas, tâches, contacts | Infomaniak ; copie horaire en place (rôle `dav_copy`) | attend les téléphones (étape 1) |
| Dépenses (Cospend) | Ardoise ([bascule-cospend-ardoise.md](bascule-cospend-ardoise.md)) | dépenses reprises le 29/12/2026, Cospend encore ouvert (étape 3) |
| Fichiers | kDrive ; rien d'autre que des exports de Cospend n'y est arrivé depuis la mi-novembre 2026 | archive (étape 4) |
| Agendas sur Homepage | liens `.ics` d'Infomaniak | étape 2 |

Rien à remplacer pour les voyages : TREK publie une adresse que l'agenda
Infomaniak peut lire. Le lien public qu'un serveur Exchange lit encore s'éteint
avec Nextcloud (accord de Sylvain, 29/12/2026).

## 1. Les téléphones (agendas, tâches, contacts)

L'ordre compte : la copie s'arrête **avant** qu'un téléphone écrive chez
Infomaniak, sinon son passage suivant y verrait des conflits.

1. Un dernier passage, sans erreur, puis arrêt et mise à l'abri de l'état (sans
   quoi le prochain déploiement rallume le timer) :

   ```bash
   sudo systemctl start dav-copy; sudo journalctl -u dav-copy -n 40 --no-pager
   ```

   En échec, s'arrêter là. Sinon :

   ```bash
   sudo systemctl disable --now dav-copy.timer
   sudo mv /var/lib/dav-copy/state.json /root/dav-copy-state.json
   ```

2. DAVx5 : compte `https://sync.infomaniak.com` avec un mot de passe
   d'application, six agendas, quatre carnets et les tâches cochés, pas l'agenda
   par défaut. **Décocher** la même chose dans le compte Nextcloud, sans le
   supprimer. Infomaniak par défaut dans Agenda, Contacts et Tasks.org.
3. Les autres comptes ne sont pas dans la copie : leurs `.ics` et `.vcf` sortent
   de l'archive (étape 4, à jouer aussi ce jour-là), à importer dans leur propre
   compte Infomaniak.
4. Fusionner la PR de retrait de `dav_copy` et suivre sa description.

Retour arrière : recocher Nextcloud dans DAVx5, remettre l'état
(`sudo install -o sylvain -g sylvain -m 0600 /root/dav-copy-state.json /var/lib/dav-copy/state.json`)
et le timer. Ce qui a été écrit chez Infomaniak entre-temps se reprend à la main.
Après la fusion (point 4), le rôle n'existe plus : annuler d'abord la PR de
retrait (avec les clés `dav_copy_*`), puis `docker.yml --tags dav_copy`.

## 2. La page d'accueil

Remplacer `homepage_calendar_ics_url` et `homepage_calendar_top_nous_ics_url`
(SOPS) par deux liens publics `.ics` d'Infomaniak, puis
`docker.yml --tags homepage`. La carte doit montrer des événements à venir.
Retirer aussi « (Nextcloud) » de sa description (`homepage_calendar_card`, rôle
`homepage`).

## 3. Cospend

Quand plus personne n'y écrit : rejouer la reprise des dépenses manquantes
(script hors dépôt `cospend-vers-ardoise.sh`, sur la VM docker en root : `essai`
puis `vrai`), puis l'étape 5 de
[bascule-cospend-ardoise.md](bascule-cospend-ardoise.md). **Jamais**
`import-cospend -replace` ici : il efface pièces jointes, plafonds, liens
d'invité et tout ce qui a été saisi dans Ardoise depuis l'import. L'appli
MoneyBuster change de compte, elle garde le reste.

## 4. L'archive

Depuis `ansible/`, en lecture seule côté Nextcloud (environ une minute) :

```bash
ansible docker -b -m script -a "../docs/runbooks/archive-nextcloud.py executable=python3"
```

Quatre lignes, toutes `OK` : événements, contacts, fichiers, base. Essayée le
29/12/2026 : 2 143 événements et tâches, 655 contacts, 599 fichiers, 522 Mo.
Les `.ics`, `.vcf` et fichiers se lisent sans Nextcloud ; `base.sql.gz` contient
tout le reste, Cospend compris. Le dossier `/root/archive-nextcloud-<date>` part
ensuite dans les archives du kDrive (données de tout le foyer : jamais dans un
dossier partagé). Le sortir de la VM, depuis le poste :

```bash
(umask 077; ssh sylvain@192.168.1.216 'sudo tar -C /root -cz archive-nextcloud-<date>' > archive-nextcloud.tar.gz)
```

Le script refuse d'écrire sur un dossier existant : après un échec, ou pour
rejouer le même jour, écarter d'abord l'ancien (`sudo mv`).

## 5. Arrêter, attendre, retirer

1. Mettre l'appli en pause ([app-en-pause.md](app-en-pause.md)) : elle ne tourne
   plus, ses données et sa sauvegarde restent. Reprise en quelques minutes.
   Le rôle `nextcloud` n'a pas encore d'interrupteur `nextcloud_enabled` :
   l'ajouter dans la même PR (« Une autre appli » de ce runbook-là), sinon le
   déploiement relance `dc@nextcloud` et la sauvegarde continue.
2. Attendre un mois sans que rien ne manque.
3. Skill `remove-app`. Le dépôt Borg reste, sauf demande expresse.
   À ne pas oublier, propre à Nextcloud : l'adresse `sylvain.cloud` sans
   sous-domaine, le client Pocket ID, la clé `nextcloud` de la passerelle IA, la
   liste blanche CrowdSec, le runbook et le script de ses mots de passe
   d'application.
