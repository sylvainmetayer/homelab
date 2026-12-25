# Rôle `deploy_watch`

Contrôleur de déploiement, **étape 1 : il observe** ([ADR 0043](../../../docs/adr/0043-controleur-de-deploiement-observation.md)). Toutes les 5 minutes, `deploy-watch.timer` lit `main`, attend que ses contrôles GitHub soient verts, calcule ce qu'il faudrait redéployer et l'annonce sur ntfy (topic `scripts`, priorité basse). Il n'a la clé d'aucun hôte : GitHub déploie toujours.

Joué par `deployer.yml` sur le LXC `deployer` (Proxmox, id 201, `192.168.1.201`), à la main, jamais par la CI. Rien d'autre ne doit tourner sur cette machine.

## Ce qu'il fait à chaque passage

1. `git fetch` de `main`. Un `main` réécrit est refusé : l'unité échoue au lieu de suivre.
2. Rien si le commit est déjà traité, ou pendant la fenêtre de calme (`deploy_window.py` du dépôt, ADR 0029).
3. Tags par `resolve_docker_tags.py` du dépôt, depuis le dernier commit traité, sur les fichiers de **chaque** commit, comme `deploy-docker-app.yaml`.
4. Rien à déployer : il avance sans interroger GitHub.
5. Sinon il lit les contrôles GitHub Actions du commit (API publique, sans jeton), ceux du déploiement exclus : en cours, il repasse ; en échec, il annonce une fois qu'il aurait attendu ; verts, il annonce ce qu'il aurait déployé.

Il exécute deux scripts de `main`, qui peuvent donc lire son jeton ntfy (topic `scripts`) : la même confiance que le déploiement lui-même.

Différence voulue avec GitHub : le déploiement actuel n'attend pas les contrôles.

État dans `/var/lib/deploy-watch/` : `done` (dernier commit traité), `decisions.jsonl` (une ligne par décision), `homelab/` (le clone). Le perdre fait seulement repartir du `main` du moment.

## Mettre en service

1. **Avant** : vérifier dans la Bbox que `192.168.1.201` est hors de la plage DHCP ([bbox-remplacee.md](../../../docs/runbooks/bbox-remplacee.md)).
2. `mise run plan-proxmox` : un seul ajout attendu, `proxmox_virtual_environment_container.deployer`. Puis `mise run apply-proxmox`.
3. Relever la clé d'hôte **sur la machine**, jamais par `ssh-keyscan` : shell du nœud Proxmox, `pct exec 201 -- cat /etc/ssh/ssh_host_ed25519_key.pub`, puis l'ajouter à `ansible/known_hosts` ([cle-hote-ssh-changee.md](../../../docs/runbooks/cle-hote-ssh-changee.md)).
4. Depuis `ansible/` : `ansible-playbook 00-setup.yaml --limit deployer -e ansible_user=root`, puis `ansible-playbook deployer.yml`.
5. Contrôler : `systemctl start deploy-watch.service; journalctl -u deploy-watch.service -n 5` dit « départ à … ». `~sylvain/.ssh/authorized_keys` ne contient pas la clé `github-actions` (`setup_refused_key` de `host_vars/deployer`).

## Comparer avec GitHub, après deux semaines

- Ses décisions : `sudo cat /var/lib/deploy-watch/decisions.jsonl`.
- Celles de GitHub : la ligne `Resolved:` du journal de chaque run, `gh run view <id> --log | grep Resolved:`.

Deux merges rapprochés peuvent être groupés d'un côté et séparés de l'autre : comparer alors l'union des tags. Relever aussi la mémoire (`systemctl show deploy-watch.service -p MemoryPeak`, `free -m`).

## Ce qui manque, volontairement

- Ni moniteur Uptime Kuma, ni alerte de connexion SSH, ni agent Beszel ou de journaux : un arrêt ne se voit qu'à l'absence d'annonces. À ajouter avant l'étape 2, où il déploiera.
- La clé SSH de déploiement et la clé age : étape 2.

## Tests

`.github/scripts/test_deploy_watch.py` (vrai git, vrai `resolve_docker_tags.py`, faux GitHub) pour la logique ; Molecule `deploy_watch` pour l'unité durcie.

## Retirer

`tofu destroy -target=proxmox_virtual_environment_container.deployer` dans `tofu/proxmox` après lecture du plan : aucune donnée à garder, aucun déploiement touché.
