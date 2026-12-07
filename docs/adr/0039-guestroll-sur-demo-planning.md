# 0039. Guestroll sur le VPS de la démo, ses fichiers dans un bucket S3 d'OVH

- **Statut** : acceptée
- **Date** : 2026-12-05

## Contexte

Guestroll (partage de photos d'événement par QR code) sert un week-end de temps en temps, et ce week-end-là il doit marcher : des dizaines d'invités envoient photos et vidéos en quelques heures. Sur la VM docker de la maison, il dépendrait du courant et de la fibre du domicile (la panne qui a déjà fait déménager ntfy, ADR 0037), d'un débit montant domestique, et d'un disque que plusieurs Gio de photos rempliraient avant de repartir dans Borg.

Deux VPS existent : flip (production de Flip Planning, OpenPost, Promptoramix, sans mémoire libre) et demo-planning (netcup, 2 vCPU, 4 Go, ADR 0038), qui ne porte que la démo publique de Flip Planning et n'a ni donnée ni sauvegarde.

## Décision

**Guestroll tourne sur demo-planning**, à côté de la démo, derrière le Newt de l'hôte (site Pangolin `demo-planning`). Le jour d'un événement, la démo se coupe à la main pour lui laisser la machine (timer de remise à zéro et deux services, README du rôle `guestroll`). `demo-planning.yml` reste lancé à la main, jamais par la CI.

**Ses fichiers vont dans un bucket S3 privé d'OVH** (`tofu/guestroll_storage`, EU-WEST-PAR sur 3 zones), par le pilote S3 de l'application. Guestroll sert chaque fichier lui-même, après contrôle d'accès : le bucket n'est jamais public. L'utilisateur S3 de l'appli ne voit que ce bucket et ne peut ni le reconfigurer, ni lister les versions.

```mermaid
flowchart LR
  G["Invités"] --> P["Pangolin"]
  P -->|"Newt, site demo-planning"| V["VPS demo-planning : Guestroll + base SQLite"]
  V -->|"HTTPS, filtre de sortie"| S3["Bucket S3 OVH versionné : fichiers"]
  V -->|"SSH port 23, hôte seul : borgmatic"| SB["Storage Box : base"]
```

**Deux protections, une par moitié :**

- la base SQLite (albums, comptes, qui a envoyé quoi) par borgmatic, vers un sous-compte Storage Box de l'hôte. C'est la première sauvegarde de demo-planning : la démo, elle, se restaure toujours de son dump ;
- les fichiers par le **versioning du bucket** : une suppression faite par l'appli pose un delete marker, la version reste 30 jours. Ils ne passent pas par Borg. Une clé de l'appli volée n'est pas couverte : elle lit l'identifiant de la version courante de chaque fichier et peut la supprimer pour de bon (`tofu/guestroll_storage/README.md`).

**Le filtre de sortie de l'hôte s'ouvre de deux noms**, résolus quand le rôle passe : l'endpoint S3 d'OVH pour les conteneurs (HTTPS), et la Storage Box pour l'hôte seul (SSH, port 23). Aucun conteneur ne gagne de SSH sortant, ni d'autre destination.

Tant que les clés du bucket et le sous-compte ne sont pas dans SOPS, le playbook déploie la démo seule.

## Alternatives écartées

- **La VM docker de la maison** (première version de la PR) : dépend du domicile un jour où tout le monde est ailleurs, débit montant domestique, photos sur un SSD d'entrée de gamme puis dans Borg.
- **flip** : pas de mémoire à côté de la production, et un afflux d'invités prendrait CPU et disque à Flip Planning.
- **Un VPS de plus** : un hôte à payer et à tenir pour un service de quelques week-ends par an.
- **Les fichiers sur le disque du VPS** (80 Go) : il faudrait les sauvegarder dans Borg, donc donner à cet hôte le volume et le temps d'une vraie sauvegarde, et un VPS perdu emporterait l'album en cours.
- **Object Lock sur le bucket**, comme `tofu/keepass_backup` : un album clos doit pouvoir être supprimé et l'espace rendu.
- **Une réplication du bucket, ou un second fournisseur** : pour des albums qui s'exportent après l'événement, le versioning suffit ; à revoir si des albums restent des années dans l'appli.
- **Laisser la démo allumée pendant un événement** : son appli a 2 Go des 4 Go, et sa remise à zéro prend les deux vCPU toutes les 30 min.

## Conséquences

- Bon : un événement ne dépend plus de la maison, seulement de Pangolin, du VPS et d'OVH.
- Bon : le disque de l'hôte ne porte que la base ; la place suit l'usage, payée au Gio.
- Bon : l'hôte perdu se reconstruit par le playbook et une restauration de la base, les fichiers n'ont pas bougé.
- Mauvais : demo-planning n'est plus un hôte sans donnée. Il porte une base avec des empreintes de mots de passe et les clés d'un bucket de photos privées, à côté d'une démo publique, sans compte, ouverte au monde. Les deux partagent le réseau `newt` ; ce qui les sépare : les conteneurs sans capacité, le refus des adresses privées par Guestroll, et le filtre de sortie.
- Mauvais : comme tout hôte sauvegardé, il porte désormais `backup_passphrase` (`/etc/borgmatic.d/guestroll.yaml`), la phrase commune à tous les dépôts Borg, sur l'hôte le plus exposé du homelab. Son sous-compte Storage Box ne lit que son propre dossier, mais la phrase lue là ouvrirait les dépôts des autres hôtes à qui en obtiendrait aussi les fichiers. Choix assumé le 2026-12-05 : la phrase commune reste, comme sur les autres hôtes ; une phrase propre à celui-ci demanderait une clé SOPS de plus et un test de restauration qui la connaisse.
- Mauvais : la perte du bucket ou du projet OVH emporte tous les fichiers. Les albums qui comptent s'exportent.
- Mauvais : la base et les fichiers se sauvegardent séparément ; une base restaurée plus ancienne que le bucket laisse des fichiers orphelins.
- Mauvais : couper et rallumer la démo est un geste manuel, à ne pas oublier dans les deux sens ; le redémarrage nocturne de l'hôte la rallume.
- Mauvais : les adresses de l'endpoint S3 sont figées dans le filtre au passage du rôle ; un changement chez OVH casse les envois jusqu'au prochain `--tags egress`.
- Mauvais : webhooks et export WebDAV réglés dans l'interface de Guestroll n'aboutissent pas sur cet hôte, sauf vers ce que sert la VM Pangolin (ntfy).
- Amendé le 06/12/2026 : le filtre de sortie s'ouvre aussi au SMTP d'Infomaniak (port 587) pour les courriels de Guestroll, et à `api.github.com` pour son avis de mise à jour. L'ADR 0038 disait qu'aucun SMTP ne sort de cet hôte : la règle porte sur la destination, donc la démo joint elle aussi ce serveur, sans compte pour y envoyer. Guestroll envoie chaque nuit une sauvegarde complète (base et fichiers) dans un second bucket du même projet OVH : une seconde copie des photos, qui ne protège ni d'une clé volée ni de la perte du projet.
- L'ADR 0038 disait l'hôte « sans sauvegarde » et sa sortie fermée à tout SSH : vrai pour la démo, plus pour l'hôte.

## Liens

- `ansible/roles/guestroll/README.md`, `tofu/guestroll_storage/README.md`, `ansible/demo-planning.yml`, `ansible/host_vars/demo-planning/`, `ansible/roles/flip_planning_demo/` (filtre de sortie), `tofu/pangolin_config/website_guestroll.tf`, `tofu/pangolin/storage_box_subaccounts.tf`.
- ADR 0038 (le VPS de la démo), ADR 0037 (ntfy hors de la maison), ADR 0030 (Pocket ID).
