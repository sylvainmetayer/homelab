# Une appli répond 503, ou son moniteur Uptime Kuma est rouge

## Symptôme

- Le moniteur « Healthcheck <Appli> » d'Uptime Kuma passe DOWN (ntfy).
- Le navigateur affiche la page d'erreur de Pangolin (502, 503 ou 504), qui montre à quel endroit la chaîne est coupée.
- Les autres applis répondent (sinon : [pangolin-injoignable.md](pangolin-injoignable.md)).

Rappel : Pangolin répond 503 dès que **toutes** les cibles de la ressource échouent à leur healthcheck, et le moniteur Uptime Kuma lit ce code comme DOWN. La page de maintenance, qui répondait 200, est coupée depuis le 01/01/2027 (`tofu/pangolin_config/maintenance.tf`).

## Diagnostic

Repérer l'hôte et le nom du service : [apps.md](../apps.md) (colonne Rôle) et `tofu/pangolin_config/website_<app>.tf` (`target.ip` = nom du conteneur, `target.port`, `hc_path`). Exemple ci-dessous avec `rss` sur la VM docker.

Deux exceptions, où l'unité `dc@` utilisateur, `/opt/apps` et Newt ne s'appliquent pas :

- **ntfy** (VM Pangolin, ni `dc@` ni Newt) : `ssh sylvain@pangolin.sylvain.cloud`, puis `sudo docker logs --tail 100 ntfy` ; relance depuis `/opt/ntfy` par `sudo docker compose up -d --force-recreate`.
- **NAS** (Jellyfin, HolyArrs) : unité **système** (`sudo systemctl status dc@jellyfin`), dossiers sous `/volume1/docker`.

```mermaid
flowchart TD
    A[Appli en 503 ou moniteur DOWN] --> B{Toutes les applis de l'hôte ?}
    B -->|oui| C[Newt de l'hôte tombé : dc@newt]
    B -->|non| D{dc@app actif ?}
    D -->|non| E[Lire le journal : image, compose, conteneur qui sort]
    D -->|oui| F{Conteneurs healthy ?}
    F -->|non| G[Logs, base pas healthy, mémoire]
    F -->|oui| H{Conteneur sur son réseau Newt ?}
    H -->|non| I[Redéployer le rôle]
    H -->|oui| J[Côté Pangolin : cible, healthcheck, tofu plan]
```

1. L'unité systemd utilisateur tourne-t-elle ?
   ```bash
   cd ansible && mise run ssh
   systemctl --user status dc@rss
   journalctl --user -u dc@rss -n 200 --no-pager
   ```
   `activating (auto-restart)` en boucle : l'unité relance `docker compose up` toutes les 15 s sans jamais abandonner (`dc@.service.j2`). Lire la cause dans le journal (image introuvable, erreur de compose, conteneur qui sort).
2. Les conteneurs sont-ils sains ?
   ```bash
   cd /opt/apps/rss
   docker compose ps
   docker compose logs --tail 100
   docker inspect --format '{{json .State.Health}}' <conteneur>
   ```
   Un conteneur `unhealthy` ou `restarting` ; une base qui n'est pas `healthy` bloque les services qui en dépendent (`depends_on: condition: service_healthy`).
3. Le conteneur exposé est-il sur le réseau qu'il partage avec Newt ? `newt-<nom>` si `newt_app_networks` (`ansible/host_vars/docker`, `pi`, `flip` ou `demo-planning`) nomme l'appli, comme `rss` ici, `newt-public` pour le Bêtisier, `newt` sinon.
   ```bash
   docker network inspect newt-rss --format '{{range .Containers}}{{.Name}} {{end}}'
   ```
   Le nom attendu est `target.ip` de `website_<app>.tf`. Absent : Newt ne peut pas le joindre.
4. Newt tourne-t-il sur l'hôte ?
   ```bash
   systemctl --user status dc@newt
   docker logs --tail 100 newt
   ```
   Si Newt est tombé, **toutes** les applis de l'hôte sont DOWN en même temps.
5. Côté Pangolin : tableau de bord `https://hall.sylvain.cloud`, la ressource, onglet des cibles : état du healthcheck et site en ligne ou non.
6. Mémoire : un conteneur collé à son `mem_limit` ralentit ou se fait tuer.
   ```bash
   sudo dmesg | grep -i "memory cgroup out of memory"
   docker stats --no-stream
   ```
   Voir [disque-plein-vm-lente.md](disque-plein-vm-lente.md).

## Réparation

- **Conteneur planté, cause passagère** : `systemctl --user restart dc@rss`.
- **Unité arrêtée ou désactivée** : `systemctl --user enable --now dc@rss`.
- **Image absente ou introuvable** (digest retiré du registre, faute de frappe dans une montée Renovate) : revenir au digest précédent par une PR de revert (voir [deploiement-ci-casse.md](deploiement-ci-casse.md)).
- **Compose ou config cassés par un déploiement** : redéployer le rôle depuis le dépôt, en vérifiant d'abord.
   ```bash
   cd ansible
   ansible-playbook docker.yml --tags rss --check --diff
   ansible-playbook docker.yml --tags rss
   ```
  Les tags de chaque rôle sont dans le playbook (`tags: rss,app`). Pour flip : `flip.yml --tags flip_planning`, `promptoramix`, `openpost`.
- **Newt en panne** : `systemctl --user restart dc@newt`. Sur flip, faire ce redémarrage depuis une session ouverte par `mise run ssh_flip` (rebond par Pangolin), jamais par `flip.internal` qui passe par ce même Newt.
- **Cible ou healthcheck faux côté Pangolin** (après un changement dans `tofu/pangolin_config`) : `tofu plan` dans `tofu/pangolin_config`, corriger le `website_<app>.tf`, appliquer. Toute cible doit porter `hc_hostname` (posé par `websites.tf`).
- **Données corrompues** : [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md).

## Vérification

```bash
systemctl --user is-active dc@rss
docker compose -f /opt/apps/rss/compose.yaml ps
```

Puis le moniteur Uptime Kuma repasse UP à sa sonde suivante (une toutes les 5 minutes, `local.http_probe`) et la page s'ouvre dans le navigateur.

## Prévention

- Toute base a un `healthcheck` et un `stop_grace_period: 60s` ; tout service un `mem_limit` à environ 2× son pic mesuré (doctrine dans [conventions/resource-limits.md](../conventions/resource-limits.md)).
- Les images sont épinglées par digest : `dc@` ne télécharge qu'une image absente, un registre en panne n'empêche pas un redémarrage.
- Un changement de routage passe par `tofu plan` dans `tofu/pangolin_config` et ses tests (`mise run tofu-test`).
