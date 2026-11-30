# Démo publique de Flip Planning : suivre le trafic et l'usage

Qui vient sur `demo-planning.sylvain.dev` et ce qu'on y fait. Une procédure,
pas un incident. La démo elle-même :
[ADR 0038](../adr/0038-demo-planning-publique.md), `ansible/demo-planning.yml`.

Écrit le 30/11/2026. Les requêtes ont été exécutées ce jour-là dans
VictoriaLogs, sur le trafic du premier jour (les essais de mise en service).
Ont rendu des données : trafic, connexions, écrans, espace animateur,
saturation, temps de réponse. N'ont rien rendu, leur syntaxe seule est donc
vérifiée : les calculs (aucun n'avait encore traversé Pangolin ; chemin lu
dans les sources de l'application) et le parcours d'un visiteur
(adresse d'exemple).

## Deux sources

| Question | Où regarder |
|---|---|
| Visites, pages vues, provenance, pays | Cloudflare, Web Analytics, site `demo-planning.sylvain.dev` (à part de la vitrine ; `tofu/planning`, sortie `demo_web_analytics_token`) |
| Ce que font les visiteurs : connexions, calculs, écrans, saturation | Journal d'accès du Traefik de Pangolin, dans VictoriaLogs (`logs.sylvain.cloud`), 30 jours |

Cloudflare Web Analytics ne pose pas de cookie et ne suit aucun événement : il
compte des pages. Le détail vient des journaux.

## Ce que les journaux ne disent pas

- **Pas le compte utilisé.** Le journal d'accès n'a pas le corps des requêtes :
  on compte les connexions, pas l'adresse saisie.
- **Pas les remises à zéro.** Leur préchauffage parle au conteneur, sans passer
  par Pangolin.
- **Les adresses IP des visiteurs y sont**, gardées 30 jours comme pour les
  autres services : une donnée personnelle, à ne pas citer en public.

## Requêtes LogsQL

Dans l'interface de `logs.sylvain.cloud`. Champs du flux `source:traefik` :
`request_host`, `method`, `path` (sans la chaîne de requête), `status`,
`duration_ms`, `client_ip`, `user_agent`
(`ansible/roles/log_agent/templates/vector.yaml.j2`).

Le filtre commun écarte le moniteur Uptime Kuma, qui sonde `/` toutes les
5 minutes. Les requêtes sur un chemin précis (connexions, calculs, espace
animateur) s'en passent : il n'y va jamais.

```
source:traefik request_host:"demo-planning.sylvain.dev" -user_agent:~"Uptime-Kuma"
```

### Trafic par jour

```
source:traefik request_host:"demo-planning.sylvain.dev" -user_agent:~"Uptime-Kuma" _time:30d
| stats by (_time:1d) count() requetes, count_uniq(client_ip) visiteurs
| sort by (_time)
```

### Connexions par jour, réussies ou non

```
source:traefik request_host:"demo-planning.sylvain.dev" method:POST path:~"^/(api/auth/connexion|j_security_check)$" _time:30d
| stats by (_time:1d, path, status) count() n
| sort by (_time, path, status)
```

`/api/auth/connexion` : les comptes à adresse (RH, responsable, lecteur).
`/j_security_check` : le compte `admin`, qui répond 302 quand il entre.

### Calculs lancés par jour

```
source:traefik request_host:"demo-planning.sylvain.dev" method:POST path:~"^/api/solve/" _time:30d
| stats by (_time:1d, status) count() calculs
| sort by (_time)
```

`POST /api/solve/async`, `/async/reference-data` et `/incremental/async`
(sources de l'application, 4.2.3 puis 5.1.0) : trois façons de demander un calcul, donc
une ligne par demande, acceptée ou refusée selon son statut. Une réponse vide
veut dire qu'aucun calcul n'a été demandé.

### Écrans et appels les plus utilisés

```
source:traefik request_host:"demo-planning.sylvain.dev" -user_agent:~"Uptime-Kuma" -path:~`\.(js|css|png|svg|ico|woff2?|map)$` _time:7d
| stats by (method, path) count() n
| sort by (n desc)
| limit 30
```

### Ouvertures de l'espace animateur

```
source:traefik request_host:"demo-planning.sylvain.dev" path:~"^/api/espace-animateur/" _time:30d
| stats by (_time:1d) count() n, count_uniq(client_ip) visiteurs
| sort by (_time)
```

### Saturation et erreurs

```
source:traefik request_host:"demo-planning.sylvain.dev" -user_agent:~"Uptime-Kuma" (status:429 or status:>=500) _time:7d
| stats by (_time:1h, status) count() n
| sort by (_time)
```

429 : le plafond de requêtes du rôle `flip_planning_demo` a servi la page
« démo saturée ». Pour voir sur quoi, remplacer la dernière ligne par
`| stats by (_time:1m, path) count() n`. Le 30/11, un seul navigateur a reçu
17 réponses 429 en une seconde sur les fichiers `chunk-*.js` de sa page, hôte
occupé par un déploiement : le plafond compte aussi les fichiers statiques.
502 ou 503 pendant une vingtaine de secondes à l'heure et à la demie : la
remise à zéro. Ailleurs (ou un 504, ou un 500) : une panne
([appli-en-panne.md](appli-en-panne.md)).

Le statut 499 (le visiteur a fermé ou quitté la page avant la réponse) est
laissé de côté exprès : il est fréquent et ne dit rien de la démo.

### Temps de réponse

Le flux SSE du solveur (`/api/jobs/stream`) reste ouvert tant que l'écran l'est,
et le journal l'écrit à la fermeture : sa durée fausserait p50 et p95, il est
écarté.

```
source:traefik request_host:"demo-planning.sylvain.dev" -user_agent:~"Uptime-Kuma" path:~"^/api/" -path:="/api/jobs/stream" _time:7d
| stats by (_time:1h) quantile(0.5, duration_ms) p50, quantile(0.95, duration_ms) p95
| sort by (_time)
```

### Parcours d'un visiteur

Remplacer `203.0.113.7` par l'adresse à suivre (lue dans une autre requête).

```
source:traefik request_host:"demo-planning.sylvain.dev" client_ip:"203.0.113.7" _time:1d
| fields _time, method, path, status
| sort by (_time)
```

## Si Cloudflare ne compte rien

1. La page sert-elle le jeton ? `curl -s https://demo-planning.sylvain.dev/api/config`
   doit contenir `cloudflareWebAnalyticsToken` non vide, et l'en-tête
   `Content-Security-Policy` de `/` autoriser `static.cloudflareinsights.com`.
2. Le jeton est-il celui du site ? `mise exec -- tofu -chdir=tofu/planning output -raw demo_web_analytics_token`
   doit être la valeur de `flip_planning_cloudflare_web_analytics_token` dans
   l'entrée `flip_planning` de `ansible/demo-planning.yml` (un `host_vars`
   serait masqué par cette entrée). Un site recréé change de jeton, et rien ne
   le signale.
3. Après correction : `ansible-playbook demo-planning.yml --tags demo_planning`.
