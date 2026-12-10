# Rôle `dav_copy`

Copie **à sens unique** des agendas, tâches et contacts de Nextcloud
(`https://sylvain.cloud/remote.php/dav/`) vers Infomaniak
(`https://sync.infomaniak.com`), étape de la migration hors de Nextcloud.

Rôle **TEMPORAIRE** : le « parallèle » de deux semaines, jusqu'à la bascule
des téléphones. Sur la VM docker (`docker.yml`, tag `dav_copy`),
`dav-copy.timer` lance chaque heure (`RandomizedDelaySec=5min`, `Persistent`)
`dav-copy.service` sous `sylvain` : `dav_copy.py … --apply --delete --json`
par `/usr/local/libexec/dav-copy-run.sh`, qui pousse ensuite `up` ou `down`
(« copie en échec (code N) », sans donnée) au moniteur Uptime Kuma
`uptime_cron_dav_copy_url` (`tofu/pangolin_config/cron_dav_copy.tf`). Unité
durcie ; identifiants en `0600 root` dans `/etc/dav-copy/` donnés à l'unité par
`LoadCredential`. Tests de l'outil : `.github/scripts/test_dav_copy.py` (job
Lint, sans réseau) ; scénario Molecule `dav_copy` (fichiers, droits, timer
éteint sans état).

Au démarrage de l'hôte, aucun passage avant `dav_copy_boot_delay_seconds` (600 s,
un `ExecStartPre`) : avant, Nextcloud n'est pas prêt et la copie échoue sur
« collection absente de la source ». Un lancement à la main juste après un
redémarrage reste « activating » jusque-là.

Bibliothèque standard seule (urllib, xml.etree, argparse).

## Mise en route (dans cet ordre)

Le rôle n'est joué que si les quatre clés existent dans
`secrets/ansible.sops.yaml` : un merge avant leur pose ne rend rien.

1. Dans `secrets/` (dépôt privé), poser les clés et leurs entrées dans
   `secrets/secrets-rotation.yaml` (mots de passe d'application, à révoquer à la
   fin) : `dav_copy_nextcloud_user`, `dav_copy_nextcloud_password`,
   `dav_copy_infomaniak_url` (URL d'agenda Infomaniak avec l'identifiant),
   `dav_copy_infomaniak_password`. Commit poussé dans `secrets/`, puis bump du
   sous-module ici (ne déploie rien).
2. Déployer sans le timer : `docker.yml --tags dav_copy` (depuis `ansible/`).
   Le rôle pose tout, laisse le timer éteint et affiche ce qui manque (et
   l'URL push vide tant que le moniteur n'existe pas).
3. **Ne plus lancer la copie depuis le poste à partir d'ici** : un passage du
   poste après la copie de l'état laisserait l'état de l'hôte en retard (objets
   écrits par le poste vus comme étrangers, conflits en cascade). Puis copier
   l'état depuis le poste, en `sylvain`, `0600` (le dossier `/var/lib/dav-copy`
   existe, `0700 sylvain`) :
   `scp ~/.local/state/dav-copy.json docker:/tmp/dav-copy.json && ssh docker 'sudo install -o sylvain -g sylvain -m 0600 /tmp/dav-copy.json /var/lib/dav-copy/state.json && rm /tmp/dav-copy.json'`.
   Sans cet état, l'outil traiterait tous les objets déjà copiés comme
   étrangers (conflits, plus de mises à jour) : le rôle ne crée **jamais** un
   état vide et n'allume le timer que si le fichier existe, et l'unité
   elle-même saute le passage sans lui (`ConditionPathExists`).
4. Appliquer le moniteur **juste avant l'étape 5**, pas plus tôt : un moniteur
   push qui ne reçoit rien passe DOWN au bout de 3 h et alerte.
   `mise run tofu pangolin_config plan`, puis apply (un `-target` sur
   `uptimekuma_monitor_push.cron_dav_copy` si le plan contient autre chose).
   Un apply complet de `pangolin_config` fait entre le merge et l'étape 5 le
   crée aussi : son alerte DOWN est alors attendue, il repasse UP au premier
   passage.
5. Rejouer `docker.yml --tags dav_copy` : il pose l'URL push et le timer
   démarre (premier passage 5 minutes après). Une CI qui rejoue `docker.yml`
   après l'étape 3 l'allume de même.

Garder le fichier d'état du poste comme sauvegarde jusqu'à la fin, sans plus
s'en servir.

## Contrôle

```bash
systemctl status dav-copy.timer dav-copy.service
journalctl -u dav-copy -n 50          # compte rendu JSON du dernier passage
sudo systemctl start dav-copy         # un passage tout de suite
```

Deux passages ne se chevauchent pas : systemd ne lance pas une seconde
instance de `dav-copy.service` (timer ou `systemctl start`) tant que la
première tourne. Arrêtée (`TimeoutStartSec=20min`, `stop`, arrêt de la VM),
la passe écrit son état avant de sortir (SIGTERM, code 143) ; un SIGKILL ou
un dépassement de `MemoryMax` perdrait celui de la passe en cours.

Un passage en échec (code 1 : collection en erreur, garde-fou de suppression,
conflit ; 2 : configuration ou découverte) met le moniteur en DOWN ; le
compte rendu dit quelle collection.

## Arrêt et retrait (fin de la migration)

`remove-app` ne s'applique pas (pas de conteneur) :

1. `sudo systemctl disable --now dav-copy.timer` **et** sortir l'état
   (`sudo mv /var/lib/dav-copy/state.json /root/dav-copy-state.json`) : tant que
   l'état est là, le prochain déploiement de `docker.yml` (CI comprise)
   rallumerait le timer ; sans lui, le rôle le laisse éteint et l'unité saute.
   Puis, après la PR de retrait, supprimer `/etc/systemd/system/dav-copy.{service,timer}`,
   `/usr/local/libexec/dav_copy.py`, `/usr/local/libexec/dav-copy-run.sh`,
   `/etc/dav-copy/` et `/var/lib/dav-copy/` sur la VM (`systemctl daemon-reload`).
2. Dans une PR : retirer l'entrée `dav_copy` de `ansible/docker.yml`, le
   dossier du rôle, `ansible/molecule/dav_copy/`, les quatre clés de
   `ansible/molecule/_shared/vars/fake_secrets.yml`, `cron_dav_copy.tf` et ses
   trois blocs de `tofu/pangolin_config/tests/invariants.tftest.hcl` (apply du
   retrait du moniteur à la main), la ligne du rôle dans
   `docs/conventions/ansible.md`.
3. Dans `secrets/` : retirer les quatre clés et leurs entrées de
   `secrets-rotation.yaml` ; révoquer les deux mots de passe d'application.
4. `grep -rn dav_copy` sur le dépôt.

## Garanties

- **Nextcloud n'est jamais écrit** : son client refuse par construction toute
  méthode autre que PROPFIND, REPORT, GET, OPTIONS (`ReadOnlyError`, testé).
- **Simulation par défaut** : sans `--apply`, le client d'Infomaniak est lui
  aussi en lecture seule ; le compte rendu dit ce qui serait créé, modifié,
  supprimé. Le fichier d'état n'est écrit qu'avec `--apply`.
- HTTPS obligatoire, authentification Basic, aucune redirection suivie.
- La sortie ne contient ni mot de passe, ni URL avec identifiant, ni contenu
  d'objet : seulement des noms de ressource tronqués à 12 caractères.

## Utilisation

Simulation (depuis la racine du dépôt) :

```bash
python3 ansible/roles/dav_copy/files/dav_copy.py \
  --source-config ~/.config/nextcloud-dav --dest-config ~/.config/infomaniak-dav \
  --collections collections.json --state ~/.local/state/dav-copy.json
```

Ajouter `--apply` pour écrire, `--delete` (avec `--apply`) pour supprimer chez
Infomaniak ce qui a disparu de Nextcloud, `--json` pour un compte rendu
lisible par machine. `--list nextcloud` ou `--list dest` liste les collections
d'un compte et leur nombre d'objets, sans rien copier (lecture seule).

Code de sortie : 0 ; 1 si une collection est en erreur ; 2 si la
configuration ou la découverte échoue.

## Identifiants

Un fichier par serveur, `0600`, lignes `CLE: valeur` ou `CLE=valeur` (espaces
autour ignorés) :

| Clé | Rôle |
|---|---|
| `USER` | identifiant ; absent, il est lu dans l'URL (`/calendars/<id>/…`, cas d'Infomaniak) |
| `MDP` | mot de passe (ou `PASSWORD`) |
| `URL` | adresse DAV ; absente, `--source-url` (défaut `https://sylvain.cloud/remote.php/dav/`) ou `--dest-url` |

`~/.config/nextcloud-dav` : `USER`, `MDP`. `~/.config/infomaniak-dav` : `URL`
(une URL d'agenda Infomaniak), `MDP`.

## Liste d'inclusion (`--collections`)

Rien n'est copié hors de cette liste. `source` est le nom de dossier ou le nom
affiché de la collection chez Nextcloud, `dest` son nom affiché chez
Infomaniak :

```json
{
  "calendars":    [{"source": "personnel", "dest": "Personnel"}],
  "addressbooks": [{"source": "contacts",  "dest": "Contacts"}]
}
```

Jamais copiés, même listés : abonnements (`subscribed`), inbox/outbox de
planification. Les agendas d'anniversaires générés et « Repas » sont à ne pas
mettre dans la liste.

## Comportement

- Objet par objet, même nom de ressource : relançable sans doublon. Un objet
  inchangé n'est pas réécrit : comparaison par contenu normalisé (pas par
  ETag, ceux des deux serveurs ne se comparent pas) ; `--state` mémorise
  ETag source → ETag destination pour ne pas tout relire.
- Normalisation : propriétés triées, noms en majuscules, repliage défait,
  `PRODID` ignoré ; vCard 4 et 3 jugées égales (groupes `item1.`, `VERSION`,
  `REV`, `TYPE` sans `voice`/`pref`, `tel:`, anniversaire sans année,
  `PHOTO` comparée par empreinte du contenu décodé).
- **Invitations** : tout `ORGANIZER`/`ATTENDEE` d'un VEVENT/VTODO reçoit
  `SCHEDULE-AGENT=CLIENT` (Infomaniak n'envoie alors rien ; repliage et
  paramètre existant gérés).
- **Agendas** absents : créés par MKCALENDAR (nom, couleur, composants
  repris), puis écriture avec reprises (`--retries 5`, `--retry-delay 3`),
  l'écriture suivant immédiatement la création échouant chez Infomaniak.
- **Carnets** absents : erreur claire pour ce carnet (Infomaniak refuse la
  création par CardDAV, 403 : à créer à la main), le reste continue.
- **Fichier d'état** (`--state`, exigé par `--apply`, écrit en `0600` de façon
  atomique, même si la passe plante) : par collection de destination, les
  objets que l'outil a **lui-même écrits**. Seuls ceux-là peuvent être
  réécrits ou supprimés. Un objet déjà présent chez Infomaniak (les 677 de
  l'agenda par défaut, par exemple) n'est jamais touché : de même nom et
  d'autre contenu, c'est une erreur « conflit », laissé tel quel. **État
  perdu** : plus aucune suppression ni mise à jour des objets déjà copiés
  (tous en « conflit » dès qu'ils changent) ; ne pas le perdre.
- **Suppressions** : un objet écrit par l'outil, présent chez Infomaniak et
  disparu de Nextcloud est « à supprimer ». Supprimé seulement avec
  `--apply --delete`, sous `If-Match` de la dernière écriture de l'outil (un
  objet retouché chez Infomaniak reste), et jamais si plus de
  `--max-delete-pct` % (défaut 10) des objets copiés disparaissent ou si la
  source est vide : la collection est sautée avec une erreur, en simulation
  aussi. Une liste source incomplète (207 partiel, 507) fait sauter la
  collection.
- Aucune redirection suivie, aucune requête vers un autre hôte que celui
  configuré (un `href` absolu d'une réponse est refusé).

## Limites connues

- Comparaison des iCal : propriétés d'un même chemin de composant mises en
  vrac (deux VALARM ne se distinguent pas) ; un serveur qui réécrit une
  propriété autre que `PRODID` ferait réécrire l'objet à chaque passage.
- Le parseur XML est celui de la bibliothèque standard : serveurs de confiance.
- `SCHEDULE-AGENT=CLIENT` ne vaut que pour VEVENT/VTODO : l'`ATTENDEE` d'une
  alarme `ACTION:EMAIL` (VALARM) n'est pas modifié ; vérifier qu'Infomaniak
  n'envoie pas ces alarmes par courriel avant la première copie.
- Comparaison des iCal : valeurs des paramètres sans casse (un `CN` qui ne
  change que de casse n'est pas propagé) ; des exceptions (RECURRENCE-ID)
  dont on échangerait les propriétés seraient jugées égales.
