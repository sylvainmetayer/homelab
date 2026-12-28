# Pangolin injoignable

## Symptôme

- **Toutes** les applis publiques tombent en même temps, sur tous les hôtes.
- `https://hall.sylvain.cloud` (le tableau de bord ; `pangolin.sylvain.cloud`, l'ancien nom, sert encore l'API aux clients pas encore migrés) ne répond pas, ou erreur de certificat.
- Les ressources privées (`docker-apps.internal`, `pi.internal`) et le
  déploiement CI (tunnel OLM) ne marchent plus non plus.
- flip perd aussi Internet : il sort par le NAT de Pangolin.

## Diagnostic

```mermaid
flowchart TD
    A[Toutes les applis publiques tombent] --> B{dig + curl hall.sylvain.cloud}
    B -->|DNS faux| B1[tofu/dns : IP lue dans le state de tofu/pangolin]
    B -->|erreur de certificat| C[Étape 4 : acme.json, clés OVH, port 80]
    B -->|pas de réponse| D{SSH répond ?}
    D -->|non| E[Étape 2 : console Hetzner, disque, réseau, fail2ban]
    E -->|VM perdue| R[reconstruction-pangolin.md]
    D -->|oui| F[Étape 3 : docker compose ps, logs pangolin, gerbil, traefik]
    F --> G[Étape 5 : ufw et pare-feu Hetzner]
    F -->|flip sans Internet| H[Étape 6 : nat-gateway]
```

1. Depuis le poste : DNS et ports.

   ```bash
   dig +short pangolin.sylvain.cloud      # doit donner l'IP de tofu/pangolin (ansible/known_hosts)
   curl -sSI https://hall.sylvain.cloud | head -1
   ssh sylvain@pangolin.sylvain.cloud
   ```

2. SSH impossible : **console Hetzner** (Cloud Console → serveur `pangolin`
   → Console). Connexion `sylvain` avec son mot de passe
   (`host_user_password_hash`). Regarder si la VM tourne, si le disque est
   plein (`df -h`), si le réseau est monté (`ip -4 addr`). Si l'IP du poste
   est bannie par fail2ban :

   ```bash
   sudo fail2ban-client status sshd
   sudo fail2ban-client set sshd unbanip <ip>
   ```

3. La pile Pangolin (unité **système**, root, `/opt/pangolin`) :

   ```bash
   sudo systemctl status pangolin
   sudo journalctl -u pangolin -n 100 --no-pager
   cd /opt/pangolin && docker compose ps
   docker logs --tail 100 pangolin
   docker logs --tail 100 gerbil
   docker logs --tail 100 traefik
   ```

   Ordre de démarrage : `pangolin` doit être `healthy` avant que `gerbil` et
   `traefik` démarrent (`depends_on` dans `ansible/roles/pangolin/templates/compose.yaml`).
   Traefik vit dans l'espace réseau de gerbil (`network_mode:
   service:gerbil`) : c'est gerbil qui publie 80, 443, 51820/udp et
   21820/udp.

4. Certificats : Traefik les tient dans `/opt/pangolin/config/letsencrypt/acme.json`.

   ```bash
   echo | openssl s_client -connect pangolin.sylvain.cloud:443 -servername pangolin.sylvain.cloud 2>/dev/null | openssl x509 -noout -dates
   docker logs traefik 2>&1 | grep -i acme | tail -20
   ```

5. Pare-feu : ufw sur la VM (`sudo ufw status`, ports de
   `host_vars/pangolin/variables.yaml`) et pare-feu Hetzner
   (`hcloud_firewall.pangolin`, `tofu/pangolin/pangolin.tf`).

6. NAT de flip : `sudo systemctl status nat-gateway` et
   `sudo iptables -t nat -S POSTROUTING | grep MASQUERADE`.

## Réparation

- **Pile arrêtée ou bloquée** : `sudo systemctl restart pangolin`. L'unité
  fait `docker compose down` puis `up -d` : gerbil et traefik sont recréés
  ensemble, rien n'est perdu (tout l'état est en montages bind sous
  `/opt/pangolin/config`).
- **Config cassée par un déploiement** : redéployer depuis le dépôt.

  ```bash
  cd ansible
  ansible-playbook pangolin.yaml --tags pangolin --check --diff
  ansible-playbook pangolin.yaml --tags pangolin
  ```

- **Base SQLite corrompue, `/opt/pangolin` perdu** : restaurer depuis Borg
  ([sauvegarde-et-restauration.md](sauvegarde-et-restauration.md), section
  SQLite ; l'appli s'appelle `pangolin`).
- **VM perdue** : [reconstruction-pangolin.md](reconstruction-pangolin.md).
- **Certificat expiré** : deux résolveurs dans `traefik_config.yml.j2`, un
  seul `acme.json`. Les jokers `*.sylvain.cloud` et `*.sylvain.dev` passent par
  un défi DNS-01 (résolveur `letsencrypt-dns`, clés OVH `pangolin_ovh_*` :
  vérifier qu'elles sont valides et que `acme.json` est accessible en
  écriture). Un certificat par nom encore dans `acme.json` passe par le défi
  HTTP sur le port 80 (`httpChallenge`, résolveur `letsencrypt`, entrée `web`) :
  vérifier que le port 80 est joignable depuis Internet (ufw et pare-feu
  Hetzner). Puis `docker restart traefik`.
- **NAT perdu** : `sudo systemctl restart nat-gateway`.

## Vérification

```bash
cd /opt/pangolin && docker compose ps   # pangolin healthy, gerbil et traefik Up
curl -sSI https://hall.sylvain.cloud | head -1
```

Les moniteurs Uptime Kuma repassent UP ; les sites Newt apparaissent en
ligne dans le tableau de bord ; flip sort de nouveau sur Internet
(`mise run ssh_flip` puis `curl -sSI https://deb.debian.org | head -1`).

## Prévention

- `pangolin.service` ne renonce jamais (`StartLimitIntervalSec=0`) et ne
  télécharge que les images absentes (`--pull missing`).
- Une montée de Pangolin, Gerbil, Traefik ou du conteneur Newt arrive groupée
  par Renovate (`pangolin-role-dependencies`) : lire les notes de version avant
  de merger, le merge déploie. Celle du Newt du LXC (`newt_service`) arrive à
  part, et `lxc.yml` se lance à la main.
- Sauvegarde nuitière de `/opt/pangolin` vers Borg, moniteur push associé.
