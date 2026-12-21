# Runbooks

Un fichier par incident, toujours le même plan : **Symptôme**,
**Diagnostic**, **Réparation**, **Vérification**, **Prévention**. En
panne : chercher le symptôme dans le tableau, ouvrir le fichier, lancer la
première commande du diagnostic. Les connexions aux hôtes et les règles
communes sont en bas, dans « Avant de commencer ». La carte
d'ensemble est dans [../architecture.md](../architecture.md), le pourquoi des
choix dans [../adr/](../adr/README.md).

> **Premier réflexe**
>
> 1. **Pangolin répond-il ?** Ouvrir `https://hall.sylvain.cloud`. Non : [pangolin-injoignable.md](pangolin-injoignable.md) d'abord (les applis publiques, le SSO et ntfy en dépendent).
> 2. **Qu'est-ce qui est rouge ?** Uptime Kuma, et les alertes ntfy et Telegram du téléphone : un seul moniteur, c'est une appli ([appli-en-panne.md](appli-en-panne.md)) ; tout est rouge, c'est un hôte ou Pangolin. Chaque message et son premier geste : [supervision.md](../supervision.md#alertes-quoi-faire).
> 3. **Ne pas faire** : `-i` avec Ansible (l'inventaire vient d'`ansible.cfg`) ; `tofu apply` de `pangolin_config` sans avoir lu le plan ; `backup.yaml` ou Newt sur la copie d'exercice de la VM docker ; viser `flip.internal` avec Ansible ; merger un rôle ou un playbook pendant une reprise (un merge déploie en production).
> 4. **Ordre de reprise** : Pangolin ([reconstruction-pangolin.md](reconstruction-pangolin.md)), puis Pocket ID (sur la VM Pangolin, [pocket-id.md](pocket-id.md)), puis la VM docker ([reconstruction-vm-docker.md](reconstruction-vm-docker.md), ou [hote-proxmox-mort.md](hote-proxmox-mort.md)), puis le reste (flip, Pi, NAS). Toute la maison perdue : les six étages de [perte-totale-maison.md](perte-totale-maison.md), qui commencent par les secrets et l'accès.
> 5. **Partir** : [mode-absence.md](mode-absence.md). Ce qui revient seul et ce qui expire : [calendrier.md](../calendrier.md).

| Incident | Fichier |
|---|---|
| Une appli répond 503, ou son moniteur Uptime Kuma est rouge | [appli-en-panne.md](appli-en-panne.md) |
| Pangolin injoignable (toutes les applis tombent ensemble) | [pangolin-injoignable.md](pangolin-injoignable.md) |
| flip injoignable (Flip Planning, Promptoramix) | [flip-injoignable.md](flip-injoignable.md) |
| Plus d'Internet sur le poste de Sylvain (DNS Blocky), un site ne charge plus, moniteur « DNS … » rouge ; bascule du DHCP de la Bbox (reportée) | [dns-blocky.md](dns-blocky.md) |
| Sauvegarde en échec, restauration d'une appli depuis Borg | [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md) |
| Test de restauration vzdump en échec (VM docker, LXC newt), copie 990 restée sur Proxmox | [test-restauration-vm.md](test-restauration-vm.md) |
| Disque plein, VM docker lente | [disque-plein-vm-lente.md](disque-plein-vm-lente.md) |
| Déploiement CI cassé, PR Renovate qui casse une appli | [deploiement-ci-casse.md](deploiement-ci-casse.md) |
| Perte de la clé age, d'une clé SSH ou d'un poste | [perte-cle-ou-poste.md](perte-cle-ou-poste.md) |
| Reconstruction complète de Pangolin depuis Borg | [reconstruction-pangolin.md](reconstruction-pangolin.md) |
| Reconstruction de flip (Flip Planning, Promptoramix) depuis Borg, sans image Hetzner : **jamais joué** | [reconstruction-flip.md](reconstruction-flip.md) |
| Reconstruction de la VM docker depuis Borg, sur un serveur Hetzner Cloud jetable : exercice chronométré, et hébergeur provisoire d'un sinistre | [reconstruction-vm-docker.md](reconstruction-vm-docker.md) |
| Reconstruction du VPS demo-planning (démo publique de Flip Planning, Guestroll) : base de Guestroll depuis Borg, bucket S3 intact, dump de référence de la démo à refaire, SMTP netcup : **jamais joué** | [reconstruction-demo-planning.md](reconstruction-demo-planning.md) |
| Un hôte a changé de clé d'hôte SSH | [cle-hote-ssh-changee.md](cle-hote-ssh-changee.md) |
| Bascule de Cospend (Nextcloud) vers Ardoise : export, import contrôlé par les soldes, gel de Cospend, retour arrière (procédure, pas un incident) | [bascule-cospend-ardoise.md](bascule-cospend-ardoise.md) |
| Mettre une appli en pause durablement, la reprendre (procédure, pas un incident) | [app-en-pause.md](app-en-pause.md) |
| Renommage du tableau de bord Pangolin en hall.sylvain.cloud (fait) : retour arrière, suite (migrer les clients, retirer l'ancien nom) (procédure, pas un incident) | [renommage-pangolin-hall.md](renommage-pangolin-hall.md) |
| Compacter la base SQLite de Pangolin (`VACUUM`) après une baisse de la rétention des journaux : mesurer d'abord, coupure de près de deux minutes, copie d'avant, retour arrière (procédure, pas un incident) | [vacuum-base-pangolin.md](vacuum-base-pangolin.md) |
| Connexion SSH refusée après durcissement (« no matching key exchange ») | [ssh-refuse-apres-durcissement.md](ssh-refuse-apres-durcissement.md) |
| Proxmox injoignable après durcissement (SSH par clé seulement, pare-feu PVE, SDN supprimé) : console physique, `pve-firewall stop`, retour de la config sshd | [proxmox-injoignable-apres-durcissement.md](proxmox-injoignable-apres-durcissement.md) |
| Changer le mot de passe d'une base Postgres ou MariaDB (procédure, pas un incident) | [mot-de-passe-base.md](mot-de-passe-base.md) |
| Monter une base PostgreSQL d'une majeure (18 vers 19…) : export, réimport, vérification, retour arrière (procédure, pas un incident) | [postgres-majeure.md](postgres-majeure.md) |
| Quelqu'un reçoit un 403 vide : CrowdSec (débannir, tester un bannissement, retour arrière) | [crowdsec.md](crowdsec.md) |
| DMARC : lire les rapports, monter d'un cran (none → quarantine → reject), ajouter un service qui envoie en notre nom ; CAA : autoriser une autorité de certification (procédure, pas un incident) | [dmarc.md](dmarc.md) |
| Copie de kDrive vers le NAS : mise en place, premier passage, moniteur « kDrive vers NAS » rouge, retrouver un fichier supprimé ou chiffré dans kDrive | [kdrive-nas.md](kdrive-nas.md) |
| Sauvegarde des bases KeePass du poste (notification « Sauvegarde KeePass en échec », première exécution, restaurer une base, test trimestriel, rétention annuelle) | [sauvegarde-keepass.md](sauvegarde-keepass.md) |
| Clients Nextcloud : qui est encore sur le mot de passe de connexion, créer un mot de passe d'application (procédure, pas un incident) | [nextcloud-mots-de-passe-application.md](nextcloud-mots-de-passe-application.md) |
| Passerelle IA (ia.sylvain.cloud) : tester une clé virtuelle, brancher une appli, remplacer une clé, journal des appels (procédure, pas un incident) | [passerelle-ia.md](passerelle-ia.md) |
| Pocket ID (fournisseur d'identité) : étapes de mise en place, secours si l'IdP tombe ou si tous les passkeys sont perdus, claims lus par Pangolin | [pocket-id.md](pocket-id.md) |
| Commits signés sur `main` : signature SSH du poste, clé de signature GitHub, bascule en squash (procédure, pas un incident) | [commits-signes.md](commits-signes.md) |
| Tester la clé age `secours` hors ligne (chaque trimestre), la remplacer (procédure, pas un incident) | [test-cle-secours.md](test-cle-secours.md) |
| Rotation planifiée des secrets : périodes par nature, procédure par secret, date à mettre à jour, alerte « Rotation des secrets » (procédure, pas un incident) | [rotation-des-secrets.md](rotation-des-secrets.md) |
| Un jeton piège a sonné (alerte ntfy urgente « Jeton piège » : clé AWS factice utilisée, fichier leurre ouvert, compte SSH fictif essayé) | [jeton-piege.md](jeton-piege.md) |
| Mises à jour des hôtes Debian (Proxmox, VM docker, Pi, flip, Pangolin : alerte ntfy du lundi, moniteurs « Mises à jour <hôte> ») et d'UGOS : Docker à la main (tous les conteneurs redémarrent), `full-upgrade`, ordre d'arrêt de Proxmox, `nas.yml` après UGOS (procédure, pas un incident) | [mises-a-jour-hotes.md](mises-a-jour-hotes.md) |
| HealthLog (sante.sylvain.cloud) : appli ou base en panne, Withings ne synchronise plus (webhook, synchronisation horaire, reconnexion), clé de chiffrement dérivée de `backup_passphrase`, restauration depuis Borg | [healthlog.md](healthlog.md) |
| Enclosed (pwpush.sylvain.cloud) : lien qui n'ouvre rien ou note déjà lue, création refusée, `enclosed-share` en échec | [enclosed.md](enclosed.md) |
| MediaManager sur le NAS : appli injoignable (Traefik du NAS, certificat), VPN gluetun tombé ou qui fuit, port redirigé de qBittorrent, liens physiques | [mediamanager-nas.md](mediamanager-nas.md) |
| Démo publique de Flip Planning : suivre le trafic (Cloudflare Web Analytics) et l'usage (requêtes VictoriaLogs sur le journal d'accès) ; procédure, pas un incident | [demo-planning-usage.md](demo-planning-usage.md) |
| planning.sylvain.dev (Cloudflare Pages) : déploiement en échec, domaine en attente, jeton du beacon, dérive du plan de `tofu/planning` | [planning-vitrine.md](planning-vitrine.md) |
| OpenPost (posts.sylvain.cloud) : créer l'app Meta, brancher une page Facebook et un compte Instagram, TikTok et YouTube (écrits, pas encore essayés), LinkedIn et X (identifiants dans SOPS), Mastodon, compte Instagram personnel écarté, les rebrancher, publication en échec (procédure, pas un incident) | [openpost-reseaux-sociaux.md](openpost-reseaux-sociaux.md) |
| Homepage : carte en erreur ou absente (agenda `ical-filter`, Supervision `kuma-summary`, cartes d'applis `apps-summary`) | [homepage-cartes.md](homepage-cartes.md) |
| Un disque du NAS meurt, ou le NAS entier : ce qui en dépend (vzdump, Jellyfin, kDrive, MediaManager), RAID 1, remise en route | [disque-nas-mort.md](disque-nas-mort.md) |
| L'hôte Proxmox est mort : réinstaller, restaurer la VM docker et le LXC newt depuis vzdump, ordre, conséquences (Blocky, Newt `proxmox-lxc`) | [hote-proxmox-mort.md](hote-proxmox-mort.md) |
| Santé des disques : alertes S.M.A.R.T. de Beszel, alerte hebdomadaire sur l'usure et les secteurs (`smart_check`), contrôle trimestriel, scrub Btrfs du NAS | [sante-des-disques.md](sante-des-disques.md) |
| Coupure de courant : exercice de démarrage à froid, réglages BIOS à vérifier, retour du secteur | [coupure-de-courant.md](coupure-de-courant.md) |
| Le Raspberry Pi ou son SSD est mort : Immich depuis Borg, Blocky, IP et réservation | [pi-mort.md](pi-mort.md) |
| La Bbox est remplacée : DHCP, DNS, réservations d'adresses, IP publique (`home_ip`), Wi-Fi | [bbox-remplacee.md](bbox-remplacee.md) |
| Intrusion supposée, la première heure : isoler, garder les traces, reconstruire, secrets à tourner, dépôts Borg, clé de CI, prévenir les utilisateurs de Flip Planning | [intrusion-premiere-heure.md](intrusion-premiere-heure.md) |
| Partir plusieurs jours (procédure, pas un incident) : couper l'automerge Renovate et les déploiements, contrôle de santé, ce que le foyer peut faire et ne pas faire, retour | [mode-absence.md](mode-absence.md) |
| Support à distance du poste (POC VNC/RDP par Pangolin) : mise en place, test, démontage complet (procédure, pas un incident) | [support-a-distance.md](support-a-distance.md) |
| Support à distance des PC de la famille (Fedora Xfce de papa, Fedora GNOME, Debian GNOME ou X11, Windows Home), installation entièrement à la main sans Ansible : site et ressource Tofu, identifiants Newt, Newt au démarrage, GNOME Remote Desktop + relais, x11vnc, UltraVNC, consentement, tests, démontage (procédure, pas un incident) | [support-a-distance-famille.md](support-a-distance-famille.md) |
| Support à distance des PC de la famille sans `tofu apply` : site et ressource créés à la main dans Pangolin, puis rattrapage du state (PR, imports, plan vide) au retour (procédure, pas un incident) | [support-a-distance-famille-sans-tofu.md](support-a-distance-famille-sans-tofu.md) |
| Pannes passées, ce qui s'est passé (symptôme, cause, ce qui a manqué, action) | [../incidents/README.md](../incidents/README.md) |
| Perte totale de la maison (NAS, Proxmox, Pi et poste ensemble) : reprise par étages avec critère de passage, où reconstruire, ce qui est perdu sans recours, feuille d'exercice « PC vierge » | [perte-totale-maison.md](perte-totale-maison.md) |

## Jamais joués

Ce qui est écrit mais n'a jamais été joué de bout en bout, relevé le 08/12/2026
dans les runbooks (mentions « jamais joué », « non joué », « pas encore
essayé », « non testé »). Les quatre premiers exercices sont datés (samedis) ;
chaque ligne dit où se trouvent les étapes : aucune procédure d'exercice n'est
ajoutée ici. Un exercice joué se raye de cette liste et se corrige dans son
runbook.

| Quoi | Pourquoi c'est important | Exercice | Comment, en une ligne |
|---|---|---|---|
| Restauration Borg d'un dépôt du NAS (Jellyfin) : [disque-nas-mort.md](disque-nas-mort.md), partie B, étape 5 | le NAS lance borgmatic dans un conteneur, la seule copie de la configuration de Jellyfin est dans Borg, et la lecture à blanc du NAS est « non joué » ([sauvegarde-et-restauration.md](sauvegarde-et-restauration.md)) | **19/12/2026** | l'étape 5.2 (extraction vers `/volume1/docker/borgmatic/restore`) et le contrôle des copies SQLite de 5.5, sans arrêter Jellyfin ni recopier dans `/volume1/docker/jellyfin/` (5.1 et 5.4), puis supprimer le dossier `restore` |
| Restauration complète de la VM docker depuis vzdump, dans une VM isolée : [test-restauration-vm.md](test-restauration-vm.md) | l'archive n'est que lue (`vma verify`), jamais restaurée ; c'est la seule copie de la VM ([ADR 0026](../adr/0026-vzdump-sur-le-nas-seul.md)), durée inconnue | **09/01/2027** | restaurer par `qmrestore` (écrit pour la vraie reprise dans [hote-proxmox-mort.md](hote-proxmox-mort.md), partie B, étape 4) ; l'isolation suit les règles de [reconstruction-vm-docker.md](reconstruction-vm-docker.md) : `drill_mode` (`docker.yml -e drill_target=drill`), jamais `backup.yaml`, jamais Newt. **Pas encore écrit** : une restauration sous un autre id que 100, réseau de la VM débranché avant le premier démarrage (comme la copie 990 du LXC), la mémoire (l'hôte a 15 Gio dont 12 pour la VM docker) et l'espace de `local-lvm` pour 190 Gio virtuels, puis la destruction de la copie |
| Reconstruction de flip depuis Borg : [reconstruction-flip.md](reconstruction-flip.md) | flip n'a pas d'image Hetzner, Borg est sa seule copie, le temps de reprise n'est pas mesuré | **23/01/2027** | **écrire d'abord la variante jetable, ne pas suivre le runbook tel quel** : l'étape 1 (`-replace=hcloud_server.flip`) remplace le vrai serveur (`-replace=hcloud_server.flip`) et reprend l'IP privée fixe et les identifiants Newt du site `flip`. La variante : un serveur Hetzner à part (autre nom, autre IP privée, pas de Newt du site `flip`), puis les étapes suivantes du runbook, sans toucher à la production |
| Perte totale de la maison, « sur table » : [perte-totale-maison.md](perte-totale-maison.md) | rien n'y a été rejoué ; plusieurs mentions « à vérifier » (dont les seconds facteurs) | **06/02/2027** | lire les étages 1 à 6 un par un depuis une autre machine, sans rien casser ni restaurer, avec la « Feuille d'exercice : reprise depuis un PC vierge » du même fichier ; chaque « à vérifier » tranché se corrige à la page |
| Remise de la configuration de l'hôte Proxmox depuis Borg (A bis) : [hote-proxmox-mort.md](hote-proxmox-mort.md) | la sauvegarde `pve_config` existe, sa restauration non ; elle ramène clés, ACME, jeton, storage `nas-backup` | non planifié | sur un Proxmox jetable (VM imbriquée), les étapes de la partie A bis |
| Remise d'un dépôt Borg depuis un instantané de la Storage Box : [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md), « Restaurer une appli », point 7 | jouée à blanc, sauf la mise en place à la place du dépôt vivant (les deux `mv`) | non planifié | le point « Mettre en place », sur un dépôt d'essai |
| Reprise complète du Pi (Immich) depuis Borg : [pi-mort.md](pi-mort.md) | la photothèque n'a qu'une copie hors du Pi ; la durée de la restauration complète n'est pas mesurée | non planifié | « Réparation » de pi-mort.md sur un SSD de rechange |
| Partie Pocket ID de la reconstruction de Pangolin : [reconstruction-pangolin.md](reconstruction-pangolin.md) | restaurer la base et la clé `pocket_id_encryption_key` n'a pas été jouée à la répétition | non planifié | à la prochaine répétition de ce runbook |
| Coupure de courant, exercice à froid : [coupure-de-courant.md](coupure-de-courant.md) | une vraie coupure a eu lieu, pas l'exercice ; les étapes 7 à 9 n'ont pas été relevées | non planifié | le runbook, étape par étape |
| Rotation des clés S3 après les anciennes versions du state : [rotation-des-secrets.md](rotation-des-secrets.md) | marquée « non testé » (le fichier racine est à tourner entier) | non planifié | la section concernée du runbook |
| TikTok et YouTube dans OpenPost : [openpost-reseaux-sociaux.md](openpost-reseaux-sociaux.md) | écrits d'après la doc amont, pas encore essayés | non planifié | au premier branchement |
| Reconstruction du VPS demo-planning depuis Borg : [reconstruction-demo-planning.md](reconstruction-demo-planning.md) | Borg est la seule copie de la base de Guestroll ; le VPS est commandé à la main chez netcup, sans Tofu ; la durée n'est pas mesurée | non planifié | écrire d'abord une variante sur un VPS jetable (ni le site Pangolin `demo-planning` ni le sous-compte en écriture), puis les étapes du runbook |
| Support à distance de la famille : [support-a-distance-famille.md](support-a-distance-famille.md) | plusieurs étapes « non testé » (Debian, Windows, SELinux, relais) | non planifié | les mentions « non testé » du fichier, sur place |

Les durées de la VM docker reconstruite depuis Borg et de Pangolin sont mesurées
([reconstruction-vm-docker.md](reconstruction-vm-docker.md), joué deux fois en
novembre 2026 ; [reconstruction-pangolin.md](reconstruction-pangolin.md)) :
elles ne sont pas dans cette liste.

## Avant de commencer

Les adresses du réseau local (192.168.x.x, plage privée RFC 1918) restent
écrites en clair dans ces pages, volontairement : on en a besoin quand plus
rien ne résout.

Toutes les commandes `mise run …` et `ansible-playbook …` se lancent depuis
`ansible/`, avec mise actif (il charge `secrets/secrets.sops.yaml` dans
l'environnement : l'inventaire dynamique en a besoin pour lire les states
Tofu).

Se connecter aux hôtes :

```bash
cd ansible
mise run ssh        # VM docker (IP lue dans l'inventaire proxmox.py)
mise run ssh_pi     # Raspberry Pi (réseau local seulement)
mise run ssh_newt   # LXC Newt du site proxmox-lxc (réseau local seulement)
mise run ssh_flip   # flip, par rebond sur Pangolin
mise run ssh_demo   # demo-planning (VPS netcup), par rebond sur Pangolin
ssh sylvain@pangolin.sylvain.cloud   # Pangolin (pas de tâche mise)
ssh sylvain@192.168.1.137            # NAS (réseau local seulement)
ssh root@192.168.1.26                # hôte Proxmox (LAN, ou pve.internal avec le client Pangolin)
```

Vérifier que le sshd de docker, du Pi, de newt-lxc et de Pangolin offre
toujours les algorithmes du rôle security, depuis le LAN : `mise run
ssh-audit` (politique `ansible/molecule/security/files/ssh-audit-policy.txt`,
quelques connexions sans authentification par hôte, que fail2ban ne compte
pas). Un hôte en échec a perdu ou changé son durcissement : relancer son
playbook en `--check --diff --tags security`.

L'inventaire vient de `ansible.cfg` (`inventory = ./inventory`, c'est-à-dire
`proxmox.py`, `hetzner.py` et `hosts` ensemble). Ne pas passer
`-i inventory/hosts` : ce fichier ne contient que les hôtes statiques (Pi,
LXC newt, NAS, hôte Proxmox), `docker.yml`, `flip.yml` ou `pangolin.yaml`
n'y trouveraient aucun hôte.

Un `tofu plan` ou un `tofu output` de `tofu/pangolin_config`, cité dans
plusieurs runbooks, suppose le module initialisé : `mise run provider-fork`
(télécharge le fork du provider Pangolin) **avant**
`mise exec -- tofu -chdir=tofu/pangolin_config init`. Son state est chiffré
comme les autres : l'environnement de mise doit porter la phrase de passe
(`TF_VAR_pangolin_config_state_passphrase`, [conventions/opentofu.md](../conventions/opentofu.md)).

Deux règles qui valent pour tous les runbooks :

- **Sylvain applique lui-même.** `tofu apply` et `ansible-playbook` sans
  `--check` touchent la production : relire le plan ou le `--check --diff`
  avant.
- **Merger sur `main` déploie** dès que la PR touche `ansible/roles/**`, un
  playbook d'hôte, ses `host_vars` ou un fichier partagé d'`ansible/`
  (`deploy-docker-app.yaml`, détail dans
  [deploiement-ci-casse.md](deploiement-ci-casse.md)). Pas `docs/**` : le
  site de docs est construit par Cloudflare Pages.
