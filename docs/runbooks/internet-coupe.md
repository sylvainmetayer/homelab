# Internet coupé à la maison

La box marche, le Wi-Fi aussi, mais plus rien ne sort. Ce qui tourne chez soi
tourne toujours : il manque seulement le chemin habituel, qui passe par
Pangolin, chez Hetzner.

Relevé le 29/12/2026 depuis le poste, à l'adresse locale de chaque service ;
aucune vraie coupure n'a été jouée.

## Ce qui marche encore

| Quoi | Comment | À savoir |
|---|---|---|
| Films, musique, livres (Jellyfin) | `http://192.168.1.137:8096` | mot de passe Jellyfin ou Quick Connect ; le bouton Pocket ID ne répond pas. Pas de diffusion vers une Chromecast. |
| Photos (Immich) | `http://192.168.1.96:2283` | l'appli déjà connectée le reste ; sinon mot de passe Immich |
| Fichiers du NAS, copie de kDrive | partage `smb://192.168.1.137/kdrive` (copie de la nuit ; `\\192.168.1.137\kdrive` sous Windows) | compte `sylvain` du NAS, le seul à lire cette copie |
| Notes, mots de passe | sur l'appareil lui-même (Obsidian, KeePass) | la synchronisation reprend au retour |
| Dépenses (appli Ardoise du téléphone) | saisir comme d'habitude | l'envoi attend le retour du réseau |
| Administration | `https://192.168.1.26:8006` (Proxmox), `http://192.168.1.137:9999` (NAS), `ssh docker.lan`, `ssh pi.lan` | comptes locaux |

Sur le poste, `https://media.sylvain.cloud`, `nas.sylvain.cloud` et
`holyarrs.sylvain.cloud` marchent aussi : Blocky connaît leurs adresses
(`blocky_custom_dns`). Ailleurs, le nom meurt cinq minutes après la coupure
(durée de vie du DNS public), d'où les adresses ci-dessus. Client Pangolin
connecté sur le poste : le couper, il prend ces noms à son compte.

## Ce qui ne marche plus, même en 4G

Toutes les applis de la VM docker (Homepage, Papra, wiki, Monica, TREK,
Karakeep, FreshRSS, HealthLog, Dawarich, Ardoise sur le site…), Immich et
Gazette par leur adresse publique : Pangolin est debout, mais la maison ne
peut plus le joindre. La VM docker ne publie pas ces applis sur le réseau
local, exprès.

Un papier urgent : le chercher dans la copie de kDrive sur le NAS, ou dans
kDrive en 4G.

## Ce qui n'est pas touché

En 4G : kDrive, les mails, Pocket ID, ntfy, Flip Planning et les démos, qui ne
sont pas à la maison. Les alertes arrivent donc : tous les moniteurs de la
maison passent au rouge ensemble, c'est le signe d'une coupure et pas de vingt
pannes.

## Que faire

1. Vérifier que c'est bien Internet : `http://192.168.1.254` (la box) répond,
   `http://192.168.1.137:8096` aussi. Si la box ne répond pas, c'est elle :
   [bbox-remplacee.md](bbox-remplacee.md). Si seul le poste est touché, c'est
   son DNS : [dns-blocky.md](dns-blocky.md).
2. Redémarrer la box une fois, puis regarder l'état du réseau chez Bouygues
   en 4G.
3. Ne rien redémarrer d'autre : les Newt se reconnectent seuls au retour.
4. Au retour, `https://home.sylvain.cloud` s'ouvre et les moniteurs repassent
   au vert. Les sauvegardes de la nuit manquées se rattrapent la nuit suivante.

## À régler une fois, à l'avance

- **Téléphones, appli Immich** : *Paramètres → Réseau → Changement automatique
  d'adresse*, nom du Wi-Fi de la maison et `http://192.168.1.96:2283` en réseau
  local, l'adresse publique en réseau externe. Android demande la localisation
  précise : sans elle, une appli ne peut pas lire le nom du Wi-Fi.
- **Télé, appli Jellyfin** : l'adresse `http://192.168.1.137:8096` au lieu du
  nom.
- **Mots de passe Jellyfin et Immich** posés et connus de chacun : un compte créé
  par Pocket ID n'en a pas, et Pocket ID n'est pas à la maison.
