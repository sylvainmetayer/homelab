# Téléphone perdu, volé ou cassé

## Symptôme

- **Perdu ou volé** : le téléphone est ailleurs, quelqu'un peut s'en servir.
- **Cassé** : il est là, mais ne s'allume plus ou son écran ne répond plus.
  Personne d'autre n'y accède : passer directement à « [Remettre en service
  un nouveau téléphone](#remettre-en-service-un-nouveau-telephone) ».

Fiche écrite depuis le dépôt le 27/12/2026, jamais jouée. Ce que le dépôt ne
sait pas est dans « [À remplir avant d'en avoir besoin](#a-remplir-avant-den-avoir-besoin) ».

## Perdu ou volé : la première heure

Dans cet ordre, depuis le poste ou n'importe quel navigateur.

1. **Le faire sonner, puis le verrouiller** : `https://android.com/find`, avec
   le compte Google du téléphone. Aucun espoir de le revoir : « Réinitialiser »
   l'efface, et il ne sera plus localisable. Si la connexion Google réclame ce
   même téléphone, prendre un code de secours ou un autre appareil déjà
   connecté.
2. **Bloquer la ligne** chez l'opérateur : la carte SIM reçoit les codes par
   SMS. Commander la nouvelle dans le même appel.
3. **La carte de paiement** du téléphone : la suspendre depuis le site de la
   banque. La carte en plastique peut continuer de marcher, demander.
4. **Les comptes en ligne ouverts sur le téléphone**, une fois le téléphone
   effacé ou abandonné (l'en déconnecter le retire de `android.com/find`) :
   Google (appareils), Infomaniak (mail, et kDrive qui porte la base KeePass :
   sessions et mots de passe d'application), Telegram (appareils, depuis le
   poste), Claude (déconnecter tous les appareils : ses connecteurs ouvrent des
   applis du homelab).
5. **Fermer les accès au homelab**, la clé SSH d'abord : elle donne root, et
   Pangolin répond depuis tout Internet.

   | Quoi | Où | Effet |
   |---|---|---|
   | Clé SSH `android` | « [Clé SSH du téléphone](#cle-ssh-du-telephone) » | plus de connexion aux hôtes, qui donne root |
   | Passkey du téléphone | `https://id.sylvain.cloud`, profil, Passkeys : supprimer celui du téléphone | plus de nouvelle connexion ; une session déjà ouverte dans son navigateur dure jusqu'à son expiration |
   | Sessions du mur | `https://hall.sylvain.cloud`, utilisateurs : son compte externe. Le supprimer coupe ses sessions, il est recréé avec ses droits à la connexion suivante ([pocket-id.md](pocket-id.md)) | le navigateur du téléphone repasse par la connexion |
   | Client Pangolin | même tableau de bord, Clients : supprimer celui du téléphone | plus d'accès aux adresses privées : NAS, box, `docker-apps.internal`, `pve.internal` |
   | Jetons des applis | « [Jetons des applis](#jetons-des-applis) » | Immich, Karakeep, Papra, OpenPost, Open WebUI et Grocy refusent l'appareil |

   Une session Pocket ID déjà ouverte survit à la suppression du passkey (une
   heure par défaut, le rôle ne pose pas `SESSION_DURATION` ; à vérifier) :
   avec elle, le mur recrée le compte sans rien demander. Une heure après,
   revérifier les Passkeys (cette session peut en ajouter un) et resupprimer
   le compte externe et le client s'ils sont revenus.

6. **La base KeePass**, si elle était sur le téléphone : son mot de passe
   maître la protège. Un doute sur lui (code vu par-dessus l'épaule, base restée
   ouverte) : le changer, puis traiter la clé age `secours` qu'elle contient
   ([perte-cle-ou-poste.md](perte-cle-ou-poste.md#cle-age-volee-ou-poste-vole)).
7. **Vol** : plainte avec le numéro IMEI, que l'assurance demande aussi (sur la
   boîte, la facture ou `https://android.com/find`).

### Clé SSH du téléphone

Sur docker, pi, flip, Pangolin, newt-lxc et demo-planning, la clé `keys/android.pub` donne
`sudo` sans mot de passe. La pose est exclusive : retirer le fichier de `keys/`
et rejouer suffit. Une clé `android` ne figure pas parmi les clés connues : une
connexion faite avec elle sonne sur Telegram.

```bash
git rm keys/android.pub
cd ansible
for h in pangolin docker pi flip demo-planning newt-lxc; do
  ansible-playbook 00-setup.yaml --limit "$h" || echo "ÉCHEC : $h garde la clé"
done
```

newt-lxc ne répond qu'à la maison, client Pangolin coupé
([acces-mobile.md](../acces-mobile.md#ssh-depuis-le-telephone-connectbot)) :
rejouer là tout hôte en échec.

La même clé ouvre le compte principal de la Storage Box, où sont les
sauvegardes : la retirer à la main de son `.ssh/authorized_keys`, Tofu ne la
suit plus ([perte-cle-ou-poste.md](perte-cle-ou-poste.md)).

Une PR suit pour garder ce retrait, sinon le prochain passage de
`00-setup.yaml` depuis `main` remet la clé. Elle enlève aussi la ligne
`android.pub` de `tofu/pangolin/storage_box.tf`, qui lit le fichier ; ou elle y
met la clé du nouveau téléphone, sans toucher à cette ligne.

### Jetons des applis

Un jeton d'accès Pangolin par appli, et pour Grocy un mot de passe dans l'URL
du serveur. `-replace` en fait un autre, l'ancien est refusé aussitôt. Dans
`tofu/pangolin_config`, lire le plan avant de confirmer :

```bash
mise exec -- tofu -chdir=tofu/pangolin_config apply \
  -replace='pangolin_resource_access_token.immich_clients["mobile"]' \
  -replace='pangolin_resource_access_token.karakeep_clients["mobile"]' \
  -replace='pangolin_resource_access_token.papra_clients["mobile"]' \
  -replace='pangolin_resource_access_token.openpost_clients["android"]' \
  -replace='pangolin_resource_access_token.openwebui_clients["android"]' \
  -replace=random_password.grocy_mobile \
  -replace=pangolin_resource_header_auth.grocy_mobile
```

Cet accès passe le mur, le compte de l'appli reste à fermer dans l'appli :

| Appli | Où couper l'appareil |
|---|---|
| Immich | Réglages du compte, appareils autorisés |
| Karakeep, Papra | Réglages, clés d'API |
| Grocy | Paramètres, Gérer les clés d'API |
| Dawarich | réglages du compte : régénérer la clé d'API du traceur |
| Nextcloud | Paramètres personnels, Sécurité, Appareils et sessions ; « Effacer cet appareil » vide aussi les fichiers de l'appli |
| HealthLog | page des intégrations, Android : déconnecter, son jeton est révoqué |
| Ardoise, MoneyBuster | `/compte`, mots de passe d'application |
| Open WebUI, OpenPost, Jellyfin | changer le mot de passe du compte ; Jellyfin : aussi Tableau de bord, Appareils |
| ntfy | le compte `sylvain` lit toutes les alertes : nouvelle valeur de `ntfy_sylvain_password` et de son hash ([rotation-des-secrets.md](rotation-des-secrets.md)), puis `pangolin.yaml --tags ntfy` |

## Sans téléphone, comment je me connecte ?

- **Applis du homelab** : le passkey d'un autre appareil. S'il n'y en a pas,
  un code à usage unique se crée sur le serveur, en SSH
  ([pocket-id.md](pocket-id.md), « Tous les passkeys perdus »).
- **Mots de passe** : la base KeePass du poste ; sans le poste non plus,
  `https://r.sylvain.dev/passwords` depuis n'importe quel navigateur
  ([perte-cle-ou-poste.md](perte-cle-ou-poste.md#poste-perdu)).
- **Alertes** : aucune n'arrive plus. Les lire sur
  `https://ntfy.sylvain.cloud` et dans Telegram sur le poste.
- **Codes à deux facteurs** générés sur le téléphone seulement : les codes de
  secours de chaque site, d'où la liste plus bas.

## Remettre en service un nouveau téléphone

1. Carte SIM, compte Google : applis et réglages reviennent de la sauvegarde
   Google, si elle était active.
2. **Signal** : l'historique ne vient pas du compte. Il revient d'une
   sauvegarde de Signal, ou de l'ancien téléphone s'il s'allume encore. Il
   demande le code PIN Signal. Signal sur le poste garde sa propre copie, mais
   ne la rend pas au téléphone.
3. **Pocket ID** : ouvrir `https://id.sylvain.cloud` sur le téléphone, « se
   connecter avec un autre appareil » (QR code), puis ajouter un passkey.
   Vérifier qu'il en reste deux.
4. **ntfy**, tout de suite après : serveur `https://ntfy.sylvain.cloud`, compte
   `sylvain`, puis les topics à suivre ([README du rôle](../../ansible/roles/ntfy/README.md)).
   Une notification d'essai prouve que les alertes arrivent.
5. **Client Pangolin** : l'installer, se connecter avec Pocket ID, vérifier que
   `https://media.sylvain.cloud` répond hors du Wi-Fi.
6. **Applis** : adresses, en-têtes et jetons par appli dans
   [acces-mobile.md](../acces-mobile.md). Les photos prises depuis le dernier
   envoi d'Immich sont perdues avec l'ancien appareil.
7. **SSH** (ConnectBot) : nouvelle clé, sa partie publique dans
   `keys/android.pub`, puis `00-setup.yaml` hôte par hôte, et dans le
   `.ssh/authorized_keys` du compte principal de la Storage Box.

## Vérifier

- `https://hall.sylvain.cloud`, Clients : un seul téléphone, le nouveau.
- Pocket ID, Passkeys : plus aucun nom de l'ancien appareil, deux au moins.
- Aucune connexion de l'ancienne clé : le journal `ssh-login-notify` dans
  VictoriaLogs, depuis l'heure de la perte. S'il y en a une :
  [intrusion-premiere-heure.md](intrusion-premiere-heure.md).

## À remplir avant d'en avoir besoin

Ce que seul Sylvain sait. Les réponses vont dans KeePass, pas ici : ce dépôt
est public.

- [ ] Quels comptes ont leur second facteur sur ce téléphone seulement ? Pour
      chacun, les codes de secours sont-ils rangés ailleurs ?
- [ ] Le compte Google s'ouvre-t-il sans ce téléphone ?
- [ ] La sauvegarde de Signal est-elle active, et sa clé rangée ?
- [ ] Un passkey Pocket ID existe-t-il sur un autre appareil que lui ?
- [ ] Le numéro IMEI et le numéro de l'opérateur sont-ils notés ?
