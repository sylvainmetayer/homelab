# 0038. Démo publique de Flip Planning sur son propre serveur, ouverte au monde

- **Statut** : acceptée
- **Date** : 2026-11-27

## Contexte

Démo publique de Flip Planning en libre accès : quatre comptes affichés sur la page (dont `admin/admin`), le scénario du site chargé avec un plan calculé, un calcul de 40 s au plus, une remise à zéro toutes les 30 min.

- La démo existante, sur flip, est en pause depuis le 2026-11-11 : flip (cx23, 2 vCPU, 4 Gio) n'a pas de mémoire à lui donner à côté de la production, d'OpenPost et de Promptoramix. Une vague de visiteurs prendrait CPU, mémoire et disque à la production.
- Les ressources Pangolin publiques ne laissent passer que FR et DE ; le public d'une démo vient de partout.

## Décision

**Un serveur à lui** : VPS Lite 1 de netcup (2 vCPU, 4 Go, 80 Go SSD, x86, 5,90 € TTC par mois, payés par 6 mois), commandé dans la console netcup, qui choisit l'emplacement (Nuremberg, Vienne ou Amsterdam).

- Tofu ne le connaît pas : hôte statique de `ansible/inventory/hosts` comme le Pi ou le NAS, configuré à la main par `ansible/demo-planning.yml`, jamais par la CI.
- Son IP publique reste hors de ce dépôt public : clé SOPS `demo_planning_ansible_host`, lue par `ansible/host_vars/demo-planning`. `ansible/known_hosts` porte sa clé d'hôte sous son nom (`HostKeyAlias`), pas sous son IP ; la clé se lit sur l'hôte.
- Rien n'y écoute pour le public : le trafic web arrive par son propre newt (site `demo-planning`, connexion sortante vers Pangolin).
- SSH n'est ouvert qu'à l'IP de Pangolin (ufw), par où Ansible rebondit comme pour flip.

**Mode démo de l'application** : le rôle `flip_planning` s'y applique avec `DEMO_INSTANCE` et `PUBLIC_INSTANCE`. Les mots de passe affichés marchent sans pouvoir être changés ; météo, webhooks, clés MCP et vrais courriels sont coupés ; un bandeau s'affiche ; un calcul à la fois (40 s au plus, file de 3, environ 30 par heure).

**Ouverte à tous les pays, sans SSO, pour cette seule ressource** : une règle PASS sur `/*` en priorité 3 (`pangolin_resource_rule.demo_planning_worldwide`), devant les règles de pays. CrowdSec reste devant. Mailpit n'est pas exposé.

**Remise à zéro toutes les 30 min** (rôle `flip_planning_demo`) :

- Un timer user arrête l'appli, supprime et recrée la base, y restaure le dump de référence, puis recrée le conteneur de l'appli (ses journaux ne couvrent qu'une demi-heure). Un préchauffage suit (connexion admin, Accueil, Planning).
- Le dump est fabriqué une fois sur l'hôte par `scripts/demo/generer-dump.sh` de l'application : ni dans l'image ni dans ce dépôt. Les mots de passe des comptes de démo (égaux à leur nom, affichés sur `/demo`) n'existent qu'en empreinte bcrypt, dans le dump et dans `flip_planning_demo_dump_password_hashes`.
- Ni sauvegarde ni moniteur Backup.
- Un Traefik de l'hôte plafonne les requêtes en cours pour toute la démo : 100, et 8 pour la lecture du plan entier (elle épuisait la mémoire jusqu'à la 4.2.0, simple précaution depuis la 4.2.2) ; fichiers statiques sous un compteur large, flux du calcul hors plafond. Au-delà, page statique « démo saturée » (429). Le test de charge du 27/11 (avant la 4.2.2) tue l'appli (OOM) vers 60 arrivées en une minute.

**Sortie filtrée sur l'hôte** (nftables, table `demo_egress`, chargée avant Docker), en plus du pare-feu d'entrée (ufw) : un conteneur compromis ne doit rien pouvoir envoyer.

- Les conteneurs ne joignent que Pangolin (Newt, HTTPS et WireGuard) : tous, pas seulement newt, donc aussi ce que la VM Pangolin sert en HTTPS (tableau de bord, Pocket ID, ntfy).
- L'hôte ne joint que DNS, NTP et HTTP(S).
- Personne ne joint les réseaux privés (10/8, 192.168/16), ni SMTP, IMAP ou SSH sortant (depuis l'ADR 0039 : l'hôte joint la Storage Box en SSH, les conteneurs le SMTP d'Infomaniak pour Guestroll).

**Bugsink** : projet à part pour la démo (DSN dans `host_vars/demo-planning`), pour ne pas consommer le quota de la production.

## Alternatives écartées

| Option | Raison |
|---|---|
| cx23 Hetzner sans IP publique, comme flip (1re version de l'ADR) | Plus en vente (7,19 € TTC quand il l'était), ni le cx33 ; cpx22 environ 24 € TTC ; cax11 (ARM, environ 7,80 € TTC) demande une image arm64 que l'application ne publie pas |
| VPS-1 d'OVH (2 vCPU, 4 Go, environ 5,40 € TTC, 2e version) | Indisponible à la commande fin novembre 2026 |
| VPS 1 de Leaseweb (4 vCPU, 6 Go, environ 5 € HT, 3e version) | Commandé, mais justificatif d'entreprise exigé ; provider Tofu officiel (1.32.1) sans VPS |
| Scaleway DEV1-S | 2 Go seulement, environ 12 € TTC avec l'IPv4 |
| Contabo | Disques et CPU réputés irréguliers, pas de provider Tofu officiel |
| AWS (EC2 spot, CloudFormation) | Environ 13 à 16 € TTC |
| Cloud Run | PostgreSQL y demande Cloud SQL, JVM à froid à chaque réveil, remise à zéro par timer qui ne s'y prête pas |
| Rallumer la démo sur flip avec `cpu_shares` | Pas de mémoire disponible ; disque et deux vCPU restent partagés, la production n'est pas protégée |
| Limite `cpus:` | Interdite par la doctrine sur un service interactif ; ne protège ni mémoire ni disque |
| Ajouter des pays (US, GB…) au filtre | Le public d'une démo vient de partout |
| Remise à zéro par la route de dump de l'application | Outil de test, à ne pas ouvrir sur une instance publique |
| Conteneur cron pour la remise à zéro | Il lui faudrait le socket Docker |

## Conséquences

- Bon : la production de flip ne partage plus rien avec la démo, sauf Pangolin.
- Bon : une base cassée ou un mot de passe changé ne dure pas plus de 30 min.
- Mauvais : tout le trafic de la démo passe par la VM Pangolin, qui porte aussi Pocket ID, ntfy et le NAT de flip. À surveiller pendant une vague (Beszel).
- Mauvais : un hôte de plus, hors de Hetzner, à payer et à tenir à jour à la main, que Tofu ne décrit pas. Son IP publique, absente de ce dépôt, reste connue de quiconque scanne : SSH fermé à tous sauf Pangolin, aucun port web ouvert.
- Mauvais : ressource ouverte à tous les pays. Tout ce que le filtre FR/DE arrêtait passe : seuls CrowdSec et le mode démo la gardent.
- Mauvais : coupure d'environ 20 s toutes les 30 min, tolérée par le moniteur Uptime Kuma (300 s, reprise à 60 s).

## Historique

- 2026-11-30 : l'ancienne démo, en pause sur flip, est décommissionnée (`decommission_app`, dépôt Borg compris) et son entrée retirée de `flip.yml`.

## Liens

- `ansible/inventory/hosts`, `ansible/host_vars/demo-planning/`, `tofu/pangolin_config/website_demo_planning.tf`, `tofu/pangolin_config/nodes.tf`, `ansible/demo-planning.yml`, `ansible/roles/flip_planning_demo/`.
- ADR de l'application sur son mode démo (dépôt `planning-equipes`).
- [0037](0037-ntfy-sur-la-vm-pangolin.md) (charge de la VM Pangolin).
