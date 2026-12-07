# 0011. Journaux centralisés : VictoriaLogs

- **Statut** : acceptée le 2026-11-09 (déployée #931, #934 ; journaux des 6 hôtes reçus le 2026-11-03 ; mesure à une semaine relevée, voir Mesure)
- **Date** : 2026-10-28

## Contexte

Les journaux restent sur chaque hôte (journald, plafonné par `host_tuning`) : un incident touchant plusieurs hôtes veut dire une session SSH par hôte. Beszel ne relaie que les 200 dernières lignes d'un conteneur, sans rien garder ([0010](0010-supervision-beszel-uptime-kuma.md)).

## Décision

**VictoriaLogs seul**, en version légère : ni Grafana, ni métriques (Beszel).

- **Serveur** : VM docker, disque local, 30 jours, plafond de 5 Gio, 320 Mio de mémoire.
- **Accès** : vmui sur `logs.sylvain.cloud`, derrière le SSO puis vmauth (64 Mio, seul à joindre le serveur ; il exige un compte : lecture pour l'interface, écriture seule pour chaque agent).
- **Agents** : un Vector par hôte (journald, conteneurs, et sur Pangolin le journal d'accès de Traefik et CrowdSec), mémoire plafonnée.
- Aucune sauvegarde : journaux reproductibles.

## Alternatives écartées

- **Pile complète node_exporter + VictoriaMetrics/VictoriaLogs + Grafana** : écartée en octobre 2026 pour son poids sur la VM docker de 12 Gio (#79). Seule la partie journaux est reprise, à mesurer.
- **Rester sur journald par hôte** : suffisant d'après #79, voir Contexte.

## Conséquences

- Mesure après une semaine : `memory.peak` du stockage, de vmauth et des agents, et l'I/O wait de la VM (Beszel). Trop lourd : retrait (`docs/architecture.md`, « Les journaux », retour arrière).
- Journaux à secrets possibles : SSO puis vmauth, aucun chemin ouvert, ni chaîne de requête du journal d'accès de Traefik.

## Mesure (2026-11-09)

Relevé à une semaine sur tous les hôtes : aucun `max`, aucun `oom_kill`, aucun redémarrage ; pics sous le double du plafond (victoria-logs 227 Mio sur 320, vmauth 28 sur 64, agents Vector de 105 à 163 sur 256), le pic étant surtout du cache de fichiers récupérable. Plafonds gardés. La VM docker manque de mémoire : ne rien monter sans signal ; à relire si un `max` apparaît sur un agent (pangolin et flip sont les plus proches, 190 et 173 Mio de moyenne sur 2 h).

## Liens

#79 ; `docs/architecture.md` (« Les journaux (VictoriaLogs) »).
