# Calendrier : ce qui expire et ce qui revient

Une page pour répondre à « qu'est-ce qui arrive bientôt, et qu'est-ce que je dois faire moi-même ? ». Quatre parties : ce qui tourne tout seul (et ce qui alerte s'il s'arrête), les corvées à faire à la main, les échéances datées, et les comptes chez les fournisseurs (ce qui s'arrête si l'un d'eux expire). Les durées et les dates viennent du dépôt ; ce qu'il ne dit pas est marqué **à vérifier**. Aucun identifiant de compte n'est écrit ici.

## 1. Automatique

Rien à faire, sauf quand le moniteur ou l'alerte correspondant sonne ([Alertes : quoi faire](supervision.md#alertes-quoi-faire)).

| Quoi | Quand | Où c'est écrit |
|---|---|---|
| vzdump (VM docker, LXC newt) | chaque soir, 21:00 | [test-restauration-vm.md](runbooks/test-restauration-vm.md) |
| Borgmatic (docker, Pangolin, Pi, flip) | chaque nuit, 01:00 ; NAS 02:30 | [sauvegarde-et-restauration.md](runbooks/sauvegarde-et-restauration.md) |
| Copie de kDrive vers le NAS | chaque jour, 04:00 | [kdrive-nas.md](runbooks/kdrive-nas.md) |
| Test de restauration Borg (CI) | le 1er et le 15, 10:00 UTC | [ci.md](conventions/ci.md#scheduled-checks) |
| Test de restauration vzdump (LXC) | le 2 et le 16, 10:00 ; fraîcheur des archives chaque matin, 07:30 | [test-restauration-vm.md](runbooks/test-restauration-vm.md) |
| Quota de la Storage Box, rotation des secrets, Trivy, résumé Renovate, tests complets | chaque lundi (03:30 à 13:00 UTC) | [ci.md](conventions/ci.md#scheduled-checks) |
| Rattrapage du déploiement | 06:00, 07:00, 09:00 UTC chaque jour ; rien de 19:00 à 08:00 Paris | [ci.md](conventions/ci.md), [ADR 0029](adr/0029-fenetre-de-calme-du-deploiement.md) |
| Mises à jour de sécurité Debian | chaque nuit | [mises-a-jour-hotes.md](runbooks/mises-a-jour-hotes.md) |
| Avis de mises à jour en attente, alerte S.M.A.R.T. hebdomadaire | chaque lundi matin (08:00, 07:30) | [mises-a-jour-hotes.md](runbooks/mises-a-jour-hotes.md), [sante-des-disques.md](runbooks/sante-des-disques.md) |
| Rapport mémoire des conteneurs | chaque lundi, 09:00 | [resource-limits.md](conventions/resource-limits.md) |
| Rapport des coûts | contrôle chaque matin 07:00, message le 1er du mois | [supervision.md](supervision.md) |
| Alertes sur les journaux, contrôle de la clé de CI, alerte « aucun abonné » de ntfy | toutes les 5 ou 10 minutes | [supervision.md](supervision.md) |
| Remise à zéro de la démo Flip Planning | toutes les 30 minutes | [ADR 0038](adr/0038-demo-planning-publique.md) |
| Remise à zéro de la démo Ardoise | toutes les heures | [ADR 0042](adr/0042-demo-publique-d-ardoise.md) |
| Miroir des dépôts GitHub (NAS) | chaque nuit, 01:30 | [git_mirror](../ansible/roles/git_mirror/README.md) |
| Contrôle du thin pool Proxmox | toutes les 6 heures | [thin_pool_check](../ansible/roles/thin_pool_check/README.md) |
| Élagage des images Docker inutilisées | chaque dimanche, 04:30 | [docker_service](../ansible/roles/docker_service/README.md) |
| GeoLite2 (filtre FR/DE de Pangolin) | chaque mercredi, 02:30 | [rôle pangolin](../ansible/roles/pangolin/README.md) |
| Certificats jokers `*.sylvain.cloud` et `*.sylvain.dev` (Let's Encrypt, DNS-01), Pangolin et NAS | renouvelés par Traefik ; contrôle du NAS chaque matin 07:00 (moniteur « Certificats NAS ») ; pas de moniteur sur les jokers de Pangolin : les trois « Certificat … » ne couvrent que `print`, `bbox-internal`, `nas-internal` | [ADR 0031](adr/0031-certificats-jokers.md) |

Les moteurs de ces horaires : les crons de `.github/workflows/`, et les `*_schedule` des rôles (`OnCalendar`). Si une ligne change, ce tableau est à corriger avec.

## 2. Corvées périodiques

À faire à la main. Une ligne qui a un moniteur ou une date lue par la CI prévient seule.

| Corvée | Période | Comment | Prévient |
|---|---|---|---|
| Tester la clé age `secours` hors ligne | chaque trimestre | `mise run test-cle-secours <fichier-de-clé>` ([test-cle-secours.md](runbooks/test-cle-secours.md)) | oui : moniteur « Rotation des secrets » à « down » après 100 jours sans test |
| Rotations des secrets | `provider` chaque année, `application` tous les deux ans, bases et chiffrement sur incident | [rotation-des-secrets.md](runbooks/rotation-des-secrets.md). L'inventaire (`secrets-rotation.yaml`) est dans le dépôt privé `secrets/`, pas ici | oui : moniteur « Rotation des secrets », 30 jours avant l'échéance |
| Clé WireGuard et certificat de ProtonVPN pour MediaManager | chaque année (le certificat lié à la clé expire au bout d'un an) | « Prolonger » ou générer une autre clé, voir la rotation dans le [README du rôle](../ansible/roles/mediamanager/README.md). Expiré, le tunnel ne monte plus : rien ne fuit, mais **aucun moniteur ne le dit** | non |
| Renouvellement des noms de domaine chez OVH | chaque année (montant « Domaines » du [rapport des coûts](../ansible/roles/cost_report/README.md)) | Renouvellement automatique activé chez OVH (confirmé par Sylvain le 08/12/2026, à revérifier quand la carte de paiement change) ; s'il échoue (moyen de paiement expiré), tout s'arrête (DNS, certificats, mail) | non |
| Test de la sauvegarde KeePass | chaque trimestre | [sauvegarde-keepass.md](runbooks/sauvegarde-keepass.md#test-trimestriel) | notification en cas d'échec du test mensuel ; le test trimestriel n'a pas de moniteur propre : il se fait le même jour que le test de la clé `secours`, que rappelle le moniteur « Rotation des secrets » |
| Santé des disques, contrôle trimestriel | chaque trimestre | [sante-des-disques.md](runbooks/sante-des-disques.md) | non |
| Revue des montants du rapport des coûts | à chaque échéance d'abonnement | `ansible/roles/cost_report/defaults/main/abonnements.yml` | non |

## 3. Échéances datées

| Date | Quoi | Ce qu'il y a à faire |
|---|---|---|
| **Fin décembre 2026 / début janvier 2027** | `dav_copy`, copie Nextcloud vers Infomaniak | Rôle temporaire (« parallèle » avant la bascule des téléphones) : fin prévue, date exacte **à fixer**. Puis `remove-app`, et révoquer les mots de passe d'application. Détail : [hôtes et capacité](hotes-et-capacite.md#essais). |
| Samedi 06/02/2027 | Exercices « jamais joués » | Datés dans [la liste des runbooks](runbooks/README.md#jamais-joues) : perte totale « sur table ». Les autres exercices y sont « non planifié ». |
| **Début février 2027** | MediaManager (à l'essai depuis le 01/11/2026) | Garder ou retirer l'essai (« Retirer l'essai » dans le [README du rôle](../ansible/roles/mediamanager/README.md)). Voir [hôtes et capacité](hotes-et-capacite.md#essais). |
| **Fin mars 2027** | Archives de Monica 3.7 (supprimée le 26/12/2026) | Garder ou détruire le dépôt Borg `monica_v4` : figé, seule copie, plus testé. Voir le [README de Monica 6](../ansible/roles/monica_crm/README.md). |
| **Mars 2027** | Blocky : bascule du DHCP de la Bbox ? | Décision à prendre vers mars 2027. Aujourd'hui seul le poste de Sylvain utilise Blocky ([ADR 0012](adr/0012-filtrage-dns-blocky.md), [dns-blocky.md](runbooks/dns-blocky.md)). |
| **06/2028** | kDrive (Infomaniak, 3 To, 3 ans) | Échéance du forfait : renouveler ou changer de stockage avant la fin ; le miroir vers le NAS ([kdrive-nas.md](runbooks/kdrive-nas.md)) laisse le temps. |

### Versions qui ne seront plus corrigées

Versions relevées sur les hôtes et dans les dépôts, dates lues sur [endoflife.date](https://endoflife.date), le 27/12/2026. Renovate propose les nouvelles versions ; ce tableau dit seulement jusqu'à quand on peut attendre.

| Fin des correctifs | Quoi | Où | Ce qu'il y a à faire |
|---|---|---|---|
| **Dépassée (19/08/2026)** | Go 1.25 | provider Pangolin du fork (`1.7.0-sylvain.6` est construit avec) | Passer à Go 1.27 dans le skill `provider-fork-release` et au prochain numéro du fork. |
| **À chaque sortie** (tous les trois mois environ) | Keycloak 26.8 | Flip Planning (flip) | Pas de version longue : prendre la suivante dès sa sortie. |
| **Courant 2027** (sans date ; 8.8 a tenu huit mois) | Redis 8.12 | Yamtrack (en pause) | Version courte : suivre Renovate, ou revenir à la 8.2 à la reprise. |
| **30/04/2027** | Node 22 | dans l'image de HealthLog (l'auteur la construit) | Rien chez nous : vérifier en mai que l'image a changé de version. |
| **01/08/2027** | OpenTofu 1.13 | `mise.toml` | Passer à la version suivante avant l'été, plan vide sur chaque module. |
| **Vers août 2027** | Go 1.27 (Go corrige ses deux dernières versions, une sort tous les six mois) | Ardoise | Prendre la version suivante à sa sortie. |
| **30/09/2027** | Nextcloud 35 | VM docker | Une version majeure à la fois, sauvegarde avant. |
| **30/09/2027** | Quarkus 3.40 (LTS) | Flip Planning | Passer à la LTS suivante. |
| **30/11/2027** | ansible-core 2.21 | `uv.lock` | Suivre la version d'`ansible`, Molecule complet. |
| **08/12/2027** | Fedora 45 | PC de Sylvain | Mise à niveau dans l'automne. |

Rien avant 2028 pour le reste : Debian 13 (08/2028, puis LTS jusqu'en 06/2030), MariaDB 11.8 (06/2028) et 12.3 (06/2029), Node 26 (04/2029), PostgreSQL 17 (11/2029) et 19 (11/2031), Redis 8.2 (Dawarich, Nextcloud ; 09/2030), Java 25 (09/2033). Le NAS est sur Debian 12 (LTS jusqu'en 06/2028) : c'est Ugreen qui le met à jour. Sans date annoncée : Proxmox 9, Docker 29, Traefik 3.8.

## 4. Comptes fournisseurs

Ce qui s'arrête si le compte expire, est suspendu ou n'est plus payé. Les identifiants ne sont pas dans cette page ; les jetons et leur rotation sont dans [rotation-des-secrets.md](runbooks/rotation-des-secrets.md).

| Fournisseur | Ce qu'il porte | Ce qui s'arrête s'il expire | Renouvellement | Runbook |
|---|---|---|---|---|
| Hetzner Cloud | VM Pangolin, VM flip, réseau privé, Storage Box (dépôts Borg de tous les hôtes) | Pangolin : tout le public et le SSO ; flip ; plus de sauvegardes hors site | facturation mensuelle ; moyen de paiement : **à vérifier** | [reconstruction-pangolin.md](runbooks/reconstruction-pangolin.md), [rotation](runbooks/rotation-des-secrets.md#hetzner) |
| netcup | VPS `demo-planning` (démos publiques de Flip Planning et d'Ardoise, Guestroll) | les démos et Guestroll ; la base de Guestroll est dans Borg | à vérifier (VPS commandé à la main dans la console) | [demo-planning-usage.md](runbooks/demo-planning-usage.md) |
| OVH | noms de domaine, DNS, bucket S3 (states Tofu, KeePass, Guestroll), défi DNS-01 des certificats jokers | domaines perdus, certificats non renouvelés, states Tofu injoignables | domaines : renouvellement automatique ; clés d'API : annuelles | [rotation](runbooks/rotation-des-secrets.md#ovh), [dmarc.md](runbooks/dmarc.md) |
| Infomaniak | kDrive (3 To, jusqu'en 06/2028), cinq boîtes mail, SMTP des applis, API de la passerelle IA, destination de `dav_copy` | mail et SMTP des applis, kDrive, passerelle IA | kDrive : jusqu'à 06/2028 ; mail : annuel, renouvellement automatique | [kdrive-nas.md](runbooks/kdrive-nas.md), [rotation](runbooks/rotation-des-secrets.md) |
| Cloudflare | sites Pages (`docs.sylvain.cloud`, `planning.sylvain.dev`, vitrines) | ces sites ; la doc de secours (ce site) devient illisible | plan gratuit (500 builds par mois, 100 projets d'après la doc Cloudflare), pas d'échéance | [planning-vitrine.md](runbooks/planning-vitrine.md), [rotation](runbooks/rotation-des-secrets.md#cloudflare) |
| PikaPods | Actual Budget et Uptime Kuma (la supervision) | Actual Budget ; **les moniteurs et leurs alertes** | annuel (62 € dans le rapport des coûts), renouvellement automatique | [supervision.md](supervision.md) |
| MaxMind | GeoLite2, le filtre de pays de Pangolin | la base de pays n'est plus mise à jour | compte gratuit, clé de licence (la doc MaxMind ne donne aucune échéance) | [rôle pangolin](../ansible/roles/pangolin/README.md) |
| ProtonVPN | tunnel WireGuard de MediaManager (NAS) | MediaManager ne télécharge plus (rien ne fuit) | certificat annuel, à prolonger à la main | [README du rôle](../ansible/roles/mediamanager/README.md) |
| GitHub | dépôt, CI, déploiement au merge, Renovate, environnements, secrets Actions | plus de déploiement ni de tests ; le dépôt public reste cloné sur le poste | gratuit ; jetons : voir la rotation | [deploiement-ci-casse.md](runbooks/deploiement-ci-casse.md) |
| Canarytokens (Thinkst) | clés AWS pièges et webhook vers ntfy | plus de jeton piège AWS ; les autres pièges (fichier, compte SSH) restent | sans échéance connue : **à vérifier** | [jeton-piege.md](runbooks/jeton-piege.md) |
| Telegram | canal d'alerte des moniteurs, de Beszel et des connexions SSH | les moniteurs n'alertent plus que sur ntfy ; Beszel (e-mail + Telegram) et les connexions SSH (Telegram seul) perdent leur canal | gratuit | [rotation](runbooks/rotation-des-secrets.md#bot-telegram) |

Fournisseurs de modèles de la passerelle IA (Anthropic, OpenRouter, Infomaniak) : une clé chacun, rotation annuelle dans [rotation-des-secrets.md](runbooks/rotation-des-secrets.md) ; sans eux seules les applis qui s'en servent tombent.
