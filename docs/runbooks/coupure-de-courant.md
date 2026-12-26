# Coupure de courant : exercice et retour du secteur

Jamais joué de bout en bout : exercice non planifié (voir [runbooks/README](README.md#jamais-joues)).

Aucun onduleur aujourd'hui : une coupure éteint d'un coup le NAS, l'hôte Proxmox, le Pi et la Bbox. Procédure, pas un incident. Une vraie coupure : aller directement à « Au retour du secteur ». L'exercice sert à prouver à froid que tout revient seul, avant que ça n'arrive pour de vrai.

L'exercice n'a **jamais été joué**, mais une vraie coupure a eu lieu : le NAS et le Pi sont revenus seuls, **pas l'hôte Proxmox** (rallumé à distance par Wake-on-LAN, VM docker et LXC ont suivi par `onboot`). Les étapes 7 à 9 n'ont pas été relevées ce jour-là.

## Au retour du secteur

1. Attendre vingt minutes avant de conclure quoi que ce soit : la Bbox, les hôtes et les applis reviennent à leur rythme.
2. Allumer ce qui n'a pas démarré, dans cet ordre : Bbox, NAS, hôte Proxmox, Pi. À distance, l'hôte Proxmox se réveille par Wake-on-LAN depuis une machine du réseau local déjà revenue (c'est ce qui l'a relancé à la vraie coupure).
3. Dérouler les étapes 7 à 9 de l'exercice (ci-dessous).
4. Plus de DNS sur le poste de Sylvain (le seul réglé sur Blocky) : [dns-blocky.md](dns-blocky.md).
5. Les sauvegardes manquées repartent à leur prochain créneau : vérifier les moniteurs le lendemain ([sauvegarde-et-restauration.md](sauvegarde-et-restauration.md)).

```mermaid
flowchart TD
    A[Courant revenu] --> B[Attendre 20 min]
    B --> C{Hôte Proxmox allumé ?}
    C -->|non| D[Wake-on-LAN depuis le LAN, ou bouton]
    C -->|oui| E[Étapes 7 à 9 : qm list, pct list, pvesm status, docker ps, disques, SSO]
    D --> E
    E --> F{DNS absent ?}
    F -->|oui| G[dns-blocky.md]
```

## Ce qui est établi, et ce qui ne l'est pas

- **VM docker et LXC démarrent avec l'hôte** : oui, `onboot: 1` sur les deux.
- **Ordre de démarrage** : LXC `order=3, up=60, down=60` ; VM, aucun ordre déclaré.
- **Applis de la VM** : reviennent seules, unités `dc@` lancées après Docker.
- **Montages NFS de `nas_storage`** : `nofail,_netdev,x-systemd.automount`, rien n'attend le NAS au démarrage.
- **Stockage `nas-backup` de Proxmox** : NFS `vers=3`. Si le NAS revient après l'hôte : à observer.
- **Hôte Proxmox, redémarre seul au retour du courant** : **non** (vraie coupure) ; resté éteint, rallumé à distance par Wake-on-LAN. **À corriger dans le BIOS**, sur place (« À faire sur place »).
- **Hôte Proxmox, Wake-on-LAN** : marche ; c'est le secours tant que le BIOS n'est pas corrigé, et après.
- **NAS DXP2800, redémarre seul au retour du courant** : oui (vraie coupure).
- **Pi** : oui (vraie coupure), démarre à la mise sous tension.
- **Bbox** : se rallume seule en général, à observer.
- **DNS pendant le retour** : le DHCP annonce le DNS de la Bbox ; seul le poste de Sylvain est réglé sur Blocky (LXC et Pi, [ADR 0012](../adr/0012-filtrage-dns-blocky.md)) : à observer tant qu'ils ne sont pas revenus.

## Exercice

À jouer un soir où personne ne dépend du réseau ni de Jellyfin. Éviter 21:00 (vzdump), 01:00 et 02:30 (borgmatic), 01:30 (miroir GitHub, `git-mirror`), 04:00 (kDrive), et 10:00 les 2 et 16 du mois (test de restauration vzdump). Les timers `kdrive-sync` et `git-mirror` sont `Persistent` : après un long arrêt, ils lancent leur copie dès le démarrage.

**On n'arrache pas le courant à des machines allumées.** L'exercice arrête tout proprement, coupe hors tension, puis observe le démarrage à froid : c'est lui qu'on veut prouver, sans risquer le RAID 1 du NAS ni la VM de l'hôte.

Avant de commencer, noter l'heure et, si possible, la consommation mesurée à la prise : la charge totale n'est qu'une estimation (55 à 80 W, pointe vers 100 W).

1. Regarder les moniteurs « Backup … » dans Uptime Kuma. Noter l'heure du dernier succès. Réussi si tous sont verts.
2. Arrêter l'hôte Proxmox : VM et LXC s'arrêtent avec lui. Noter la durée. Réussi : moins de 3 min, aucun invité en erreur.
3. Arrêter le NAS. Noter la durée. Réussi : volume démonté proprement.
4. Arrêter le Pi en dernier. Noter la durée. Réussi : pas de vérification de disque au démarrage suivant.
5. Couper au mur pendant 2 min. Noter l'heure. Réussi : tout est éteint.
6. Rétablir le courant, **sans rien allumer à la main**. Noter l'heure de démarrage de chaque machine. Réussi : les quatre démarrent seules.
7. Sur l'hôte `qm list`, `pct list`, `pvesm status` ; `docker ps` sur la VM et le Pi. Noter ce qui manque. Réussi : tout revient en moins de 20 min, `nas-backup` actif.
8. Page des disques de Beszel, `smartctl -A` sur chaque disque, `cat /proc/mdstat` au NAS. Noter l'écart avec les [relevés](sante-des-disques.md). Réussi : aucune nouvelle erreur, `md1` en `[UU]` et sans ligne `resync` ou `recovery` ; `sdc` peut manquer (décroché du bus USB).
9. Ouvrir `photos.sylvain.cloud` et une appli derrière le SSO. Noter le temps jusqu'au retour. Réussi : accès rétabli, sites Newt en ligne.

Une machine qui ne démarre pas seule à l'étape 6 : corriger son réglage dans le BIOS, puis rejouer les étapes 5 et 6.

**Limite de l'exercice.** Une machine arrêtée proprement puis privée de courant se comporte comme sur le réglage « Power On », pas comme après une vraie coupure : avec « Last State » (dernier état), elle reste éteinte, alors qu'une coupure subie allumée la relancerait. Lire donc le réglage dans le BIOS (« Power On » ou « Last State »), sans se fier au seul résultat de l'étape 6 ; si c'est « Last State », l'exercice ne prouve rien pour cette machine.

## À faire sur place : le BIOS de l'hôte Proxmox

Aucun réglage du dépôt ne rallume une machine éteinte : c'est le BIOS du mini PC qui décide, et il ne se change qu'avec un écran et un clavier (pas d'IPMI).

1. Arrêter l'hôte proprement (un soir, hors des créneaux de l'exercice), le rallumer en entrant dans le BIOS.
2. Chercher « Restore on AC Power Loss » (aussi « AC Power Recovery », « After Power Failure », « State After G3 », souvent sous Power, Chipset ou ACPI) et le passer à **« Power On »**. Pas « Last State » : après un arrêt propre suivi d'une coupure, la machine resterait éteinte.
3. Laisser le Wake-on-LAN activé au même endroit (« Wake on LAN », « Power On by PCI-E »), et couper « ErP » ou « Deep Sleep » s'il existe : il coupe l'alimentation de veille, donc le réveil par le réseau et parfois le retour automatique.
4. Prouver : étapes 2, 5 et 6 de l'exercice pour l'hôte seul (arrêt, coupure au mur 2 min, retour du courant sans toucher au bouton).
5. Noter le résultat et corriger la ligne « Hôte Proxmox, redémarre seul » plus haut.

## Prévention

Pas d'onduleur pour l'instant : on prouve d'abord le retour à froid. D'abord une semaine de mesure à la prise wattmètre (décidé le 26/12/2026), puis le choix ; candidat : Eaton Ellipse PRO 650 FR, environ 170 €, pilote `usbhid-ups` noté 5 dans la [liste de NUT](https://networkupstools.org/stable-hcl.html) (compter les prises secourues : NAS, hôte, Pi, Bbox). Si un onduleur arrive, il faudra une ADR, un rôle NUT et une section ici. Le disque USB `sdc` du NAS ne compte pas : il est défaillant et gardé sans y compter ; il a décroché du bus USB ([relevés](sante-des-disques.md)).
