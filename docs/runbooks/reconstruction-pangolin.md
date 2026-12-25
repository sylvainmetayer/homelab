# Reconstruction complète de Pangolin depuis Borg

Jamais joué d'une traite : la partie Pocket ID l'a été à part, le 25/12/2026, dans une copie isolée.

Le serveur en place vient d'un ancien snapshot Packer (Packer a quitté le
dépôt). Une reconstruction repart de `debian-13` nu + `user_data.yaml`, puis
`00-setup.yaml` et `pangolin.yaml`, puis la restauration de `/opt/pangolin`
(config, base SQLite, certificats Let's Encrypt) depuis son dépôt Borg.

```mermaid
flowchart TD
    A[VM Pangolin perdue ou irrécupérable] --> B{Serveur encore chez Hetzner<br>et pas de compromission ?}
    B -->|oui| C[Reprise rapide : restaurer l'image de la veille<br>console Hetzner, Backups, Restore]
    C --> C2[pangolin.yaml --check --diff puis sans --check,<br>tofu plan de pangolin_config]
    B -->|non : compromission, projet Hetzner perdu, serveur supprimé| D[Reconstruction depuis Borg]
    D --> D1[1 serveur, 2 DNS, 3 clé d'hôte, 4 setup + clé de sauvegarde]
    D1 --> D2[5 restaurer /opt/pangolin, Pocket ID, ntfy]
    D2 --> D3[6 le reste de la play, 7 known_hosts par PR]
    D3 --> V[Vérification]
    C2 --> V
```

**Avant tout cela, la reprise rapide** : les sauvegardes Hetzner de la VM
sont actives (`backups = true`, 7 images glissantes, une par jour). Si le
serveur existe encore chez Hetzner et que la panne n'est pas une
compromission :

1. Restaurer l'image de la veille (console Hetzner → serveur → Backups →
   Restore) : même IP, même clé d'hôte, pas de DNS ni de `known_hosts` à
   toucher, base SQLite de la veille. L'image ramène le disque à son état
   d'alors.
2. Rejouer ce qui a été déployé depuis : `ansible-playbook pangolin.yaml
   --check --diff`, puis sans `--check`.
3. `tofu plan` dans `tofu/pangolin_config` : ressources, cibles, jetons ou
   sites créés depuis l'image manquent dans la base restaurée, `tofu apply` les
   recrée.

Après une compromission, ou si le projet Hetzner est perdu, c'est la
reconstruction ci-dessous, depuis Borg (hors Hetzner).

## Symptôme

La VM Pangolin est perdue ou irrécupérable (disque corrompu, compromission,
suppression). Tout le homelab public est coupé, flip n'a plus d'Internet, la
CI ne déploie plus.

## Diagnostic

Avant de reconstruire, s'assurer qu'une réparation ne suffit pas
([pangolin-injoignable.md](pangolin-injoignable.md)) : console Hetzner,
mode rescue, puis la restauration d'une sauvegarde Hetzner (plus haut).
Une reconstruction change l'IP publique et la clé d'hôte SSH.

Le dépôt Borg de Pangolin (`ssh://<user>@<server>:23/./pangolin/pangolin`) se
lit depuis n'importe quel hôte avec le sous-compte en lecture seule
`restore-test` : clé, `<user>`, `<server>`, clé d'hôte, phrase de passe et
`--bypass-lock` sont dans
[sauvegarde-et-restauration.md](sauvegarde-et-restauration.md#lire-un-depot-depuis-un-autre-hote-sous-compte-restore-test)
(vérifié à la répétition, voir « Répéter la reconstruction » plus bas).

Préalables communs (poste, clé age, SOPS, sous-module, `mise run init-pangolin`) :
étage 1 de [perte-totale-maison.md](perte-totale-maison.md) ; pour une panne de
la seule VM Pangolin, un poste normal les a déjà.

## Réparation

1. **Recréer le serveur** (`tofu/pangolin`).
   - Serveur déjà supprimé chez Hetzner : `mise run plan-pangolin` propose de le
     recréer, `mise run apply-pangolin`.
   - Les sauvegardes Hetzner disparaissent avec le serveur (suppression ou
     `-replace`) : pour garder une image, convertir d'abord la dernière en
     snapshot (console Hetzner → serveur → Backups → Convert to snapshot).
   - Serveur encore là mais irrécupérable : `hcloud_server.pangolin` porte
     `prevent_destroy = true`. Le lever temporairement dans
     `tofu/pangolin/pangolin.tf`, puis :

     ```bash
     cd tofu/pangolin
     tofu plan -replace=hcloud_server.pangolin    # relire : seul le serveur (et ce qui en dépend) bouge
     tofu apply -replace=hcloud_server.pangolin
     ```

     Remettre `prevent_destroy` ensuite.

   `var.image` vaut `debian-13` par défaut (`tofu/pangolin/variables.tf`) :
   le nouveau serveur part de l'image publique, plus du snapshot Packer. La route NAT de flip
   (`hcloud_network_route.nat`) suit l'IP privée du nouveau serveur.

2. **DNS** : les enregistrements A de `tofu/dns` lisent l'IP dans le state de
   `tofu/pangolin`. `tofu plan` puis `tofu apply` dans `tofu/dns`.

3. **Clé d'hôte** : relever l'empreinte depuis la **console Hetzner**
   (`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`), jamais par
   `ssh-keyscan`, puis remplacer la ligne `pangolin,pangolin.sylvain.cloud,<IP>`
   et le commentaire d'empreinte dans `ansible/known_hosts`
   ([cle-hote-ssh-changee.md](cle-hote-ssh-changee.md)).

4. **Configuration de base, puis la clé de sauvegarde** :

   ```bash
   cd ansible
   ansible-playbook 00-setup.yaml --limit pangolin
   ansible-playbook pangolin.yaml --tags setup    # rôle borgmatic : nouvelle clé de root
   ansible-playbook backup.yaml                   # l'autorise chez le sous-compte backup-pangolin
   ```

5. **Restaurer `/opt/pangolin` avant de lancer la pile.** Le rôle `pangolin`
   crée les dossiers et la config, mais la base SQLite (ressources,
   utilisateurs, sites, SSO) et `acme.json` (jokers compris, ADR 0031)
   viennent de Borg. La clé OVH `pangolin_ovh_*` doit être dans
   `secrets/ansible.sops.yaml` avant le premier démarrage : sans elle, le rôle
   ne rend ni le résolveur `letsencrypt-dns` ni ses variables, et
   sylvain.dev (réglé par Tofu sur ce résolveur) n'a plus de certificat
   renouvelable. Un `acme.json` perdu recrée le compte ACME : mettre son URI
   dans le CAA `issuewild` (`tofu/dns/caa.tf`), sinon le joker est refusé. Il faut que
   `borgmatic` ait sa config `/etc/borgmatic.d/pangolin.yaml` : la déposer
   avec `ansible-playbook pangolin.yaml --tags backup`. Puis, en root :

   ```bash
   borgmatic=/root/.local/bin/borgmatic
   config=/etc/borgmatic.d/pangolin.yaml
   $borgmatic list --config $config
   mkdir -p /root/restore/pangolin
   $borgmatic extract --config $config --archive latest --destination /root/restore/pangolin
   systemctl stop pangolin 2>/dev/null || true
   cp -a /root/restore/pangolin/opt/pangolin/. /opt/pangolin/
   cp /root/restore/pangolin/var/lib/borgmatic-sqlite/pangolin/opt_pangolin_config_db_db.sqlite /opt/pangolin/config/db/db.sqlite
   ```

   Le conteneur tourne en root : le fichier SQLite reste `root:root`
   `0644`, comme le crée le `cp` de root (umask 022). L'archive pèse
   ~2,3 Go (la base) : `config/db/backups/`, les copies que Pangolin fait
   avant chaque migration (~2 Go pièce), est exclu de Borg et purgé après
   30 jours (`pangolin_db_copies_retention_days`). Les archives antérieures
   au changement en contiennent encore (~10 Go) : compter ~3 min
   d'extraction et ~20 Go libres sur le disque.

   **Pocket ID aussi, avant l'étape 6.** Il tourne sur cette VM
   (`/opt/pocket-id`, rôle `pocket_id`) et a son propre dépôt Borg
   (`pocket_id`) : comptes, passkeys, clients OIDC et groupes y sont. Sans
   cette restauration, l'étape 6 le démarre sur un dossier vide, et le mur
   de Pangolin saute vers un fournisseur d'identité sans aucun compte : plus
   personne ne se connecte aux applis. Le `--tags backup` ci-dessus a déposé
   sa config en même temps que celle de Pangolin. En root :

   ```bash
   borgmatic=/root/.local/bin/borgmatic
   config=/etc/borgmatic.d/pocket_id.yaml
   $borgmatic list --config $config
   mkdir -p /root/restore/pocket_id
   $borgmatic extract --config $config --archive latest --destination /root/restore/pocket_id
   mkdir -p /opt/pocket-id/data
   cp -a /root/restore/pocket_id/opt/pocket-id/data/. /opt/pocket-id/data/
   cp /root/restore/pocket_id/var/lib/borgmatic-sqlite/pocket_id/opt_pocket-id_data_pocket-id.db /opt/pocket-id/data/pocket-id.db
   cp /root/restore/pocket_id/var/lib/borgmatic-sqlite/pocket_id/opt_pocket-id_data_francis.db /opt/pocket-id/data/francis.db
   chown -R 65532:65532 /opt/pocket-id/data
   ```

   Les bases vivantes sont exclues de l'archive : seules les copies de
   `borgmatic-sqlite` sont cohérentes, d'où les deux autres `cp` (`francis.db`,
   depuis la v3 : réglages et sessions). Le conteneur tourne
   en `65532:65532` (`pocket_id_uid`, `pocket_id_gid`) : il ne peut pas
   écrire dans une base restée `root:root`. `compose.yaml` et
   `.env` sont rendus par le rôle à l'étape 6, inutile de les recopier ; la
   clé `pocket_id_encryption_key` de SOPS doit être celle d'avant, elle
   déchiffre les secrets de la base. Joué le 25/12/2026 dans une copie isolée
   sur la VM Pangolin (réseau Docker `--internal`, dossier effacé ensuite) :
   9 s, bases intègres, même clé de signature publiée que le vrai (preuve que
   la clé de chiffrement est la bonne), mêmes lignes partout sauf le journal
   d'audit et les tâches internes. Pas essayé : une connexion par passkey, qui
   exige la vraie adresse.

   **ntfy : rien d'obligatoire.** Il tourne aussi sur cette VM (`/opt/ntfy`,
   rôle `ntfy`, [ADR 0037](../adr/0037-ntfy-sur-la-vm-pangolin.md)) : l'étape 6
   le redéploie, comptes, droits et jetons compris (déclarés dans
   `server.yml`), et les téléphones se reconnectent seuls. Son dépôt Borg
   (`ntfy`) ne rend que les réglages et abonnements de l'interface web
   (`user.db`) ; les messages en cache sont perdus (non sauvegardés). Pour
   les reprendre, avant l'étape 6, même geste que pour Pocket ID avec
   `/etc/borgmatic.d/ntfy.yaml` : copier
   `var/lib/borgmatic-sqlite/ntfy/opt_ntfy_data_user.db` de l'archive en
   `/opt/ntfy/data/user.db`, au nom de l'utilisateur de déploiement
   (`chown -R sylvain: /opt/ntfy`). Pas encore joué.

6. **Le reste de la play** (pile, Pocket ID, ntfy, NAT, sécurité) :

   ```bash
   ansible-playbook pangolin.yaml --check --diff
   ansible-playbook pangolin.yaml
   ```

7. **CI** : la CI joint Pangolin par `pangolin.sylvain.cloud` et vérifie sa
   clé contre `ansible/known_hosts` : committer la nouvelle ligne (étape 3)
   par PR avant le prochain déploiement.

## Vérification

```bash
cd /opt/pangolin && docker compose ps
curl -sSI https://hall.sylvain.cloud | head -1
```

- Le tableau de bord montre les ressources et les sites ; chaque Newt
  (docker, pi, flip, LXC) se reconnecte seul (même endpoint, l'ancien nom
  `https://pangolin.sylvain.cloud`, mêmes identifiants, puisque la base est
  restaurée).
- Pocket ID a retrouvé ses comptes : `https://id.sylvain.cloud` ouvre la
  connexion par passkey (pas l'écran de création du premier compte), et une
  appli derrière le mur s'ouvre après cette connexion
  ([pocket-id.md](pocket-id.md)).
- ntfy répond et les téléphones y sont revenus : le moniteur « Healthcheck
  ntfy » est UP, `docker logs --since 2m ntfy | grep "Server stats"` montre
  `subscribers` au-dessus de 0, un message de test arrive.
- `tofu plan` dans `tofu/pangolin_config` ne montre pas de dérive importante.
- flip sort de nouveau sur Internet ([flip-injoignable.md](flip-injoignable.md)).
- Le lendemain, le moniteur de sauvegarde de Pangolin est UP.

## Répéter la reconstruction

Sur une VM jetable (`cx23`, `debian-13`, sans réseau privé), détruite ensuite :
~45 min de bout en bout. Contrôles : base intègre (`pragma integrity_check`),
certificats Let's Encrypt valides, pile (pangolin, gerbil, traefik, crowdsec)
saine, pages servies avec `curl --resolve`. Ce qu'il faut savoir :

- **Toujours partir de `main` à jour** : une branche ancienne déploie un
  rôle d'avant les derniers merges.
- **Sur un serveur pas encore rattaché au réseau privé**, `nat_gateway`
  échoue (« 10.0.0.1 and the default route both go through eth0 ») :
  normal, le rattachement vient de `tofu/pangolin`. Pour une répétition,
  `--skip-tags nat`.
- **Viser la VM, jamais le vrai serveur** : l'hôte `pangolin` de
  l'inventaire vient du state (`hetzner.py`). La répétition passe donc un
  inventaire à elle (`-i /chemin/inventory.ini`, une ligne `[hetzner]` puis
  `pangolin ansible_host=<IP de la VM> ansible_user=sylvain` : le nom
  `pangolin` garde ses `host_vars`) et son propre fichier de clés d'hôte
  (`ANSIBLE_SSH_ARGS="-C -o ControlMaster=auto -o ControlPersist=600s -o
  ServerAliveInterval=30 -o ServerAliveCountMax=3 -o
  UserKnownHostsFile=/chemin/known_hosts -o StrictHostKeyChecking=yes"`),
  sans toucher à `ansible/known_hosts`. Chaque commande ad hoc sur la VM
  (`systemctl …`) passe par ce même inventaire ou par `ssh` vers son IP.
- **Pour répéter sans toucher à la production** : jamais `backup.yaml` (il
  remplacerait la clé du vrai sous-compte de Pangolin ; même règle pour la
  copie de la VM docker, [reconstruction-vm-docker.md](reconstruction-vm-docker.md)),
  restaurer par `restore-test` ; `--skip-tags backup,beszel_agent,monitoring` (un second
  agent Beszel avec le même jeton ferait clignoter le vrai) ;
  `systemctl disable --now borgmatic.timer` après `--tags setup` (sans la
  config d'app, sautée par `--skip-tags backup`, il échoue sans rien
  pousser ; mais un `--tags backup` y poserait l'URL push du vrai moniteur
  de sauvegarde, que la sauvegarde, clé non autorisée, passerait DOWN à
  01:00) ; `geoipupdate.timer` pousse sur le vrai moniteur `GeoIP Pangolin`
  (mercredi 02:30) : le couper aussi si la VM passe la nuit ;
  `-e ssh_login_notify_enabled=false` sur `00-setup.yaml` ; une clé d'hôte
  générée d'avance et donnée par `ssh_keys` de cloud-init, ce qui évite
  `ssh-keyscan`. Les DNS ne bougent pas : les Newt restent sur le vrai
  serveur.

## Prévention

- Faire un exercice à blanc de temps en temps : extraire la dernière archive
  de Pangolin dans `/root/restore` et vérifier que la base SQLite s'ouvre
  (`sqlite3 <fichier> 'pragma integrity_check'`).
- Une Primary IP Hetzner réservée éviterait le changement d'IP (DNS,
  `known_hosts`) : non utilisée aujourd'hui.
