# Perte de la clé age perso, d'une clé SSH ou d'un poste

## Symptôme

- `sops` refuse de déchiffrer (`no key could decrypt the data key`) :
  `~/.config/sops/age/keys.txt` (chemin lu par défaut par sops et par `.sopsrc`) perdue ou abîmée.
- La clé SSH perso (agent KeePassXC, `~/.ssh/keepassxc.pub` côté client)
  n'ouvre plus les hôtes.
- Un poste perdu ou volé : c'est les deux à la fois, avec en plus le risque
  qu'un tiers les ait.

## Diagnostic

```mermaid
flowchart TD
    A[Quelque chose est perdu] --> B{Quoi ?}
    B -->|clé age perso, pas volée| C[Clé age perso perdue : déchiffrer avec pro ou secours,<br>nouvelle clé, updatekeys, rotate]
    B -->|clé age ou poste volé| D[C, plus rotation des secrets eux-mêmes :<br>l'historique git reste lisible]
    B -->|clé SSH perso| E[Clé SSH perso : autre clé ou console,<br>keys/perso.pub, 00-setup.yaml hôte par hôte]
    B -->|poste perdu| F[Premier geste : base KeePass par r.sylvain.dev/passwords,<br>puis C et E, révoquer sessions et jetons]
    B -->|clé age de la CI ou clé de déploiement| G[Sections dédiées plus bas]
    D --> E
```

Ce qui déchiffre quoi (`.sops.yaml`) :

| Destinataire age | `secrets/secrets.sops.yaml` | `secrets/ansible.sops.yaml` |
|---|---|---|
| `perso` | oui | oui |
| `pro` | oui | oui |
| `secours` | oui | oui |
| `github-actions` (CI) | non | oui |

Tous post-quantiques (`age1pq1…`) depuis le 30/10/2026. Où sont les clés
privées (réponse de Sylvain, 08/12/2026) :

- `perso` : sur le poste (`~/.config/sops/age/keys.txt`) ;
- `pro` : sur l'ordinateur du travail ;
- `secours` : **deux copies**, une copie hors ligne, rangée en lieu sûr, et une
  copie dans la base KeePass synchronisée par kDrive. La seconde survit à la
  perte de la maison (la base se récupère depuis un navigateur, voir
  « [Poste perdu](#poste-perdu) ») ; l'emplacement de la première reste hors du
  dépôt, qui est public.

Clés SSH autorisées sur les hôtes : tous les `keys/*.pub` (`perso`, `pro`,
`android`, `github-actions`), posés en **exclusif** par `00-setup.yaml` :
une clé absente de `keys/` est retirée. `keys/perso.pub` sert aussi à
`tofu/pangolin` (`hcloud_ssh_key.keepassxc`, `user_data` de Pangolin).
Hors de cette pose, une clé remplacée reste autorisée tant qu'on ne l'a pas
retirée à la main : le compte principal de la Storage Box (`ssh_keys` en
`ignore_changes`, son `.ssh/authorized_keys` fait foi), le NAS et l'hôte
Proxmox (exclus de `00-setup.yaml`). Rien ne rejoue `00-setup.yaml` en CI :
`--limit` hôte par hôte, à la main.

## Réparation

### Clé age perso perdue (pas volée)

1. Déchiffrer avec une autre clé, `pro` ou `secours` :

   ```bash
   SOPS_AGE_KEY_FILE=/chemin/vers/secours.key sops decrypt secrets/secrets.sops.yaml > /dev/null && echo ok
   ```

   `SOPS_AGE_KEY_FILE` ne remplace pas les autres clés : sops les additionne
   (`SOPS_AGE_KEY`, `~/.config/sops/age/keys.txt`, `~/.ssh/id_ed25519` ;
   `.sopsrc` n'est lu que par l'extension d'éditeur). Ici, peu importe
   laquelle ouvre ; pour prouver qu'une clé précise ouvre, l'isoler :
   [test-cle-secours.md](test-cle-secours.md).
2. Créer la nouvelle clé : `age-keygen -pq -o ~/.config/sops/age/keys.txt` (chmod 600 ;
   post-quantique, `age1pq1…`, ~2 000 caractères). Sa clé publique :
   `age-keygen -y ~/.config/sops/age/keys.txt`.
3. Remplacer la ligne `# perso` dans les **deux** règles de `.sops.yaml`.
4. Rechiffrer la clé de données pour les nouveaux destinataires, puis la
   renouveler (consigne en tête de `.sops.yaml`) :

   ```bash
   sops updatekeys secrets/secrets.sops.yaml
   sops updatekeys secrets/ansible.sops.yaml
   sops rotate -i secrets/secrets.sops.yaml
   sops rotate -i secrets/ansible.sops.yaml
   ```

5. Commit des deux fichiers dans le sous-module, poussé sur le `main` de
   `homelab-secrets` ; `.sops.yaml` et le bump du sous-module (`git add
   secrets`) dans une PR de `homelab`, merge. Vérifier : `sops decrypt
   secrets/secrets.sops.yaml > /dev/null`.

### Clé age volée, ou poste volé

Tout ce qui précède, **plus** : l'historique git garde les anciennes versions
chiffrées, que la clé volée ouvre toujours (celui de `homelab-secrets`, et
celui, public, de `homelab` jusqu'au 30/10/2026,
[ADR 0018](../adr/0018-secrets-depot-prive.md)). `sops rotate` ne protège que
l'avenir. Il faut donc **changer les secrets eux-mêmes** : jetons cloud
(Hetzner, OVH, Cloudflare, Proxmox, S3, Uptime Kuma), mots de passe des
applis, `TF_VAR_state_encryption_passphrase` et celle du state de
`pangolin_config` (`TF_VAR_pangolin_config_state_passphrase` =
`tofu_state_passphrase`), identifiants Newt. Commencer
par ceux qui ouvrent le plus (jetons Hetzner et OVH, clés S3 des states).
`backup_passphrase` ne se change pas d'un coup : chaque dépôt Borg la
connaît (`borg key change-passphrase` dépôt par dépôt, jamais joué : ordre et
pièges dans [rotation-des-secrets.md](rotation-des-secrets.md#quoi-tourner-dans-quel-ordre)). Les
snapshots de la Storage Box ne sont pas effaçables par un hôte, mais le compte
principal Hetzner, lui, le peut : changer son mot de passe en priorité.

La base KeePass du poste contient une copie de la clé age `secours` (l'autre copie est hors ligne). Si le mot de passe maître de KeePass, ou le partage kDrive qui porte la base, a pu fuiter, **remplacer `secours`** : [Remplacer la clé `secours`](test-cle-secours.md#remplacer-la-cle-secours).

### Clé SSH perso perdue ou volée

Volée : générer la nouvelle clé, puis commencer par l'étape 7, cette clé ne
sonne que sur newt-lxc.

1. Se connecter avec une autre clé autorisée (`pro`, `android`), ou par la
   console (Hetzner pour Pangolin et flip, Proxmox pour la VM docker, accès
   physique pour le Pi), avec le mot de passe de `sylvain`.
2. Remplacer `keys/perso.pub` par la nouvelle clé publique.
3. Rejouer la pose des clés, hôte par hôte, en vérifiant d'abord :

   ```bash
   cd ansible
   ansible-playbook 00-setup.yaml --limit pangolin --check --diff
   ansible-playbook 00-setup.yaml --limit pangolin
   ```

   `authorized_key` est exclusif : l'ancienne clé est retirée. Garder une
   session ouverte pendant ce temps.
4. `tofu/pangolin` : `mise run plan-pangolin`. `keys/perso.pub` change
   `hcloud_ssh_key.keepassxc` ; si le plan veut **remplacer** le serveur
   Pangolin ou flip (attribut `ssh_keys`), ne pas forcer : `prevent_destroy`
   le bloquera, et la clé posée par Ansible suffit. À vérifier sur le plan.
5. Storage Box : `ansible/backup.yaml` envoie les clés avec la clé perso du
   compte principal (agent SSH). Mettre la nouvelle clé dans les clés du
   compte principal de la Storage Box (console Hetzner).
6. GitHub : retirer l'ancienne clé de son compte si elle y était.
7. `ssh_login_notify` : une clé de `ssh_login_notify_known_fingerprints`
   (défauts du rôle : `keys/perso.pub` et `keys/github-actions.pub` ; liste
   vide sur newt-lxc, `host_vars/newt-lxc`) **ne sonne pas sur le téléphone**.
   Une clé `perso` volée, comme la clé de CI, ne déclenche donc une alerte
   Telegram immédiate que sur newt-lxc
   ([ADR 0027](../adr/0027-connexions-ssh-cles-connues.md)). La clé de CI a en
   plus le contrôle `ci_key_audit` : une connexion hors de tout run de
   déploiement alerte en quelques minutes (ntfy urgent et moniteur « Clé de CI :
   contrôle » ; une connexion pendant un vrai run passe). Chercher ses
   connexions dans
   `journalctl -t ssh-login-notify --grep 'clé connue'` (aussi dans
   VictoriaLogs). **Volée : faire cette étape dès le début** : retirer
   l'ancienne empreinte des défauts du rôle, ajouter la nouvelle
   (`ssh-keygen -lf` sur la nouvelle clé publique : `keys/perso.pub` reste
   l'ancienne avant l'étape 2), puis sur chaque hôte qui l'utilise
   (docker, flip, pangolin, pi, demo-planning : un hôte oublié reste muet)
   `ansible-playbook 00-setup.yaml --tags ssh_login_notify --limit <hôte>`, et pour
   l'hôte Proxmox `ansible-playbook pve.yml --tags ssh_login_notify`.
   Une clé absente de la liste sonne : l'oubli se voit. Clé de CI : changer
   aussi `ci_key_audit_fingerprint` (défauts du rôle `ci_key_audit`), puis
   `ansible-playbook docker.yml --tags ci_key_audit` ; sinon ce contrôle ne
   reconnaît plus aucune connexion et se dit aveugle au déploiement suivant.

### Poste perdu

Premier geste, poste **et** téléphone perdus : la base KeePass se récupère
depuis n'importe quel navigateur à `https://r.sylvain.dev/passwords`
(redirection du dépôt `1y` vers un partage kDrive, sans compte Infomaniak).
Le partage demande son propre mot de passe, la base son mot de passe maître :
les deux sont à connaître de tête. Sur une machine qui n'est pas la sienne,
ne garder ni le fichier ni la session une fois le nécessaire récupéré.

Les deux sections précédentes, plus : révoquer les sessions et jetons GitHub
du poste (`gh auth status`, paramètres GitHub), le client Pangolin du poste
(tableau de bord, Clients), les mots de passe enregistrés.

### Clé age de la CI (`github-actions`) à changer

Sur fuite, ou pour la tourner (entrée `github_actions_sops_age_key` de
`secrets/secrets-rotation.yaml`). La clé reste en mémoire :

```bash
KEY=$(age-keygen -pq 2>/dev/null | grep '^AGE-SECRET-KEY-PQ-1')
printf '"%s"' "$KEY" | sops set --value-stdin secrets/ansible.sops.yaml '["github_actions_sops_age_key"]'
printf '%s\n' "$KEY" | age-keygen -y   # clé publique, pour la ligne `# github-actions`
unset KEY
```

Puis remplacer la ligne `# github-actions` de la règle d'Ansible dans
`.sops.yaml`, `sops updatekeys` et `sops rotate -i` sur
`secrets/ansible.sops.yaml`, mettre à jour l'entrée de
`secrets/secrets-rotation.yaml`, commit dans le sous-module (poussé), puis
`.sops.yaml` et le bump du sous-module en PR. **Juste après le merge** :
`tofu -chdir=tofu/github apply` avec
`-replace='github_actions_environment_secret.this["production/SOPS_AGE_KEY"]'`
(le plan ne montre pas le changement de valeur sans lui). Entre le merge et
l'apply, un déploiement CI ne déchiffre plus ; le run suivant rattrape. Pas
d'apply avant le merge : `main`, chiffré pour l'ancienne clé, casserait à
son tour.

### Clé de déploiement de `homelab-secrets` à changer

La CI clone le sous-module `secrets/` avec `HOMELAB_SECRETS_SSH_KEY`, clé de
déploiement en lecture seule (`tofu/github/repository_homelab_secrets.tf`).
Elle n'ouvre que du chiffré ; sur fuite quand même :
`tofu -chdir=tofu/github apply -replace=tls_private_key.homelab_secrets_deploy`
(clé publique et secret Actions suivent dans le même apply). Un poste volé
clone `homelab-secrets` avec sa propre clé SSH : la retirer du compte GitHub
(« Clé SSH perso perdue ou volée », étape 6).

## Vérification

```bash
sops decrypt secrets/ansible.sops.yaml > /dev/null && echo sops ok
cd ansible && mise run ssh      # puis mise run ssh_flip, ssh sylvain@pangolin.sylvain.cloud
```

Le prochain run de `deploy-docker-app.yaml` passe (la clé `github-actions`
n'a pas changé).

## Prévention

- La clé `secours` existe pour ce cas : la garder en deux copies (hors ligne,
  et dans la base KeePass synchronisée par kDrive), et vérifier
  chaque trimestre qu'elle déchiffre encore
  ([test-cle-secours.md](test-cle-secours.md) ; le moniteur « Rotation des
  secrets » le rappelle après 100 jours).
- Plusieurs clés SSH autorisées (`perso`, `pro`, `android`) : la perte d'une
  ne ferme pas la porte.
- Le mot de passe de `sylvain` (hash `host_user_password_hash`, généré par
  `mise run generate_password`) est ce qui ouvre la console : le garder dans
  le gestionnaire de mots de passe.
