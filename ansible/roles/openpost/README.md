# openpost

[OpenPost](https://github.com/getopenpost/openpost) (v9.0.2) sur
**https://posts.sylvain.cloud** : planification de publications sur les réseaux
sociaux, pour le foyer. Hôte **flip**, `dc@openpost`, un seul conteneur
`openpost` (binaire Go, PostgreSQL 17 embarqué depuis la v8 et médias sous
`./data`, réseau `newt`).
Derrière le SSO de Pangolin (rôle `openpost`, groupe Pocket ID du même nom),
puis le login d'OpenPost.

Il remplace Postiz, essayé puis retiré le 2026-11-11 : sa pile (Temporal,
PostgreSQL, 1,6 Gio) ne tenait pas sur flip. La démo de Flip Planning est
restée en pause depuis cet essai (`docs/runbooks/app-en-pause.md`).

Projet jeune (premier commit en mars 2026) qui publie plusieurs versions par
semaine : Renovate les propose, jamais d'automerge (image de
`path_bypass_images.json`), et une montée migre la base au démarrage, sans
retour arrière autre que la sauvegarde. L'image est épinglée par digest (amont
ni signée ni attestée) et rien ne part vers l'amont : mise à jour, télémétrie et
diagnostics d'erreurs (`app.openpo.st`, allumés par défaut) sont coupés dans
`env.j2`.

## Premier démarrage

1. `tofu/pangolin_config` (skill `pangolin-config-plan`), puis
   `ansible-playbook flip.yml --tags openpost`.
2. T'ajouter au groupe `openpost` dans Pocket ID, ouvrir
   https://posts.sylvain.cloud et **créer le premier compte** : il est
   administrateur de l'instance. Utiliser la même adresse e-mail que ton
   compte Pocket ID.
3. Laisser l'inscription ouverte (`openpost_disable_registrations: false`) :
   `OPENPOST_DISABLE_REGISTRATIONS` ferme aussi la création de compte par un
   premier login Pocket ID (`identity/service.go`, `insertJITUser`, v7.38.6),
   pas seulement l'inscription par mot de passe. La page n'est atteinte que
   derrière le mur Pangolin, donc par le groupe `openpost` (décidé le
   2026-11-11).
4. `ansible-playbook docker.yml --tags homepage` pour le lien sur Homepage.

## Connexion par Pocket ID

Bouton « Pocket ID » sur la page de login : le fournisseur OIDC « d'instance »
d'OpenPost, posé par le rôle (`OPENPOST_OIDC_*`) depuis les sorties Tofu du
client `openpost` (`pocket_id.tf`). Rien à saisir. Rappel
`https://posts.sylvain.cloud/api/v1/auth/oidc/instance/callback`, PKCE,
e-mail vérifié exigé. Non documenté en amont : lu dans le code
(`config.go`, `identity/service.go`, v7.38.6).

- **Compte existant** (le tien, créé par mot de passe) : OpenPost ne relie pas
  par e-mail. Connecté en local, lier l'identité depuis le profil (sécurité,
  identités liées) ; ensuite le bouton ouvre ce compte.
- **Nouveau venu du foyer** : son premier login Pocket ID crée son compte
  (`OPENPOST_OIDC_JIT_ENABLED`), le groupe `openpost` est la barrière.
- **Ne pas passer le SSO en « obligatoire »** dans les réglages de
  l'organisation sans identité liée : tout l'espace de travail répond alors 403
  (vécu le 2026-11-11). Sortie : sur flip,
  la requête `update organization_sso_policies set mode = 'disabled'` par le
  `psql` de « Base de données » plus bas.
  `OPENPOST_SSO_BREAK_GLASS_EMAILS` (non posé) exempte des comptes de cette
  obligation.
- Les fournisseurs créés à la main dans l'organisation (SSO d'organisation)
  sont un autre mécanisme, sans bouton sur la page de login : inutiles ici.

Le mot de passe local (et les passkeys d'OpenPost) restent : c'est le secours
si Pocket ID est en panne, avec « mot de passe oublié » par mail.

## Médias : `/media/*` passe le mur, pas le contrôle d'OpenPost

Instagram, Threads, Facebook et TikTok téléchargent le média depuis leurs
serveurs : Pangolin ouvre `/media/*` sans SSO et depuis tout pays
(`tofu/pangolin_config/website_openpost.tf`), comme le demande la doc amont.
OpenPost garde la porte derrière (`handlers/media_serving.go`, v9.0.2) : un média
(`/media/<uuid>`) ne sort qu'avec une session qui a accès à l'espace de
travail, ou par un lien signé à durée limitée (`sig`, `exp`), celui qu'il
remet aux réseaux. Sans l'un ni l'autre : 401. Relu à chaque montée de
l'image (`path_bypass_images.json`).

## Réseaux sociaux

Les identifiants se saisissent dans l'interface (Settings → Instance →
Configuration → Provider apps), chiffrés dans la base avec
`OPENPOST_ENCRYPTION_KEY` : rien dans SOPS, sauf LinkedIn (plus bas) et X (runbook). L'app développeur se crée à la main
chez chaque fournisseur ; l'URL de redirection est toujours

    https://posts.sylvain.cloud/api/v1/accounts/<réseau>/callback

(`facebook`, `instagram`, `threads`, `youtube`, `linkedin`, `x`, `tiktok` ; la
valeur exacte est dans le guide de chaque réseau,
`https://openpo.st/docs/self-hosting/integrations/<réseau>`, à recopier telle
quelle des deux côtés).

| Réseau | Où créer l'app | À savoir |
|---|---|---|
| Facebook (pages) | developers.facebook.com | pages seulement, pas de profil ; droit `pages_manage_posts` ; sans revue Meta, seuls les comptes ajoutés à l'app publient |
| Instagram | la même app Meta | compte professionnel, par login Instagram direct ou page Facebook liée |
| Threads | app « Threads API » | s'inviter comme testeur |
| YouTube | console.cloud.google.com, client OAuth, API YouTube Data v3 | écran de consentement en « test » : jeton de 7 jours ; projet non audité : vidéos privées |
| LinkedIn | linkedin.com/developers | profil seul ; identifiants dans SOPS, voir « LinkedIn » plus bas |
| X | console.x.com, OAuth 1.0a en lecture et écriture | payant à l'usage, crédits à acheter ; clés dans SOPS (`openpost_x_api_key`, `openpost_x_api_key_secret`) et plafond de 1 $ par mois posés par le rôle (`OPENPOST_X_MONTHLY_BUDGET_MICROUSD`) ; runbook, « X » |
| TikTok | developers.tiktok.com, Login Kit et Content Posting API | preuve de propriété du domaine pour l'envoi par URL (`/media/`) ; app non auditée : publication directe privée |
| Pinterest, Telegram, bot Discord | — | pas dans le formulaire : JSON `OPENPOST_PROVIDER_APPS`, non câblé dans le rôle |

Pas à pas de Facebook et d'Instagram (app Meta, permissions, test, dépannage),
de TikTok et de YouTube (écrits le 2026-11-16, pas encore essayés) :
`docs/runbooks/openpost-reseaux-sociaux.md`.

### LinkedIn

Seul réseau dont l'app passe par SOPS et non par l'interface : clés SOPS
`openpost_linkedin_client_id` et `openpost_linkedin_client_secret` (jamais de
défaut dans le rôle : une clé SOPS ne porte pas le nom d'une variable du
rôle), rendues en `LINKEDIN_CLIENT_ID` et
`LINKEDIN_CLIENT_SECRET` (`config.go`, v7.38.6). Dans Provider apps l'entrée
est en lecture seule ; les autres réseaux restent dans la base. Avec
`OPENPOST_DISABLE_LINKEDIN_THREAD_REPLIES=true` : l'app n'a que les produits
en libre-service, sans quoi la connexion du compte échoue ; pas de fil de
discussion. Les deux apps, la page LinkedIn créée pour elles, la demande
d'accès aux pages et la bascule :
`docs/runbooks/openpost-reseaux-sociaux.md`, « LinkedIn ».

Bluesky (mot de passe d'application), Mastodon et les autres réseaux fédérés se
branchent depuis l'espace de travail, sans app développeur.

## Banques d'images

La recherche d'images libres du sélecteur de médias s'allume dès qu'une de ces
clés SOPS existe (`OPENPOST_STOCK_MEDIA_ENABLED`, `templates/env.j2`) :

| Clé SOPS | Où la créer |
|---|---|
| `openpost_unsplash_access_key` | unsplash.com/oauth/applications, l'« Access Key » (pas la Secret key) ; 50 requêtes par heure en mode démo |
| `openpost_pixabay_api_key` | pixabay.com/api/docs, connecté |

Pexels (`OPENPOST_PEXELS_API_KEY`) n'est pas câblé. Chaque clé posée dans SOPS
a son entrée dans `secrets/secrets-rotation.yaml` (`docs/conventions/secrets.md`).
Le conteneur tourne en `TZ: Europe/Paris` (compose), comme les autres rôles.

## IA

Depuis la v7.40.2, OpenPost appelle une passerelle compatible OpenAI
(`OPENPOST_AI_BASE_URL`, il y ajoute `/chat/completions`) : ici la passerelle
IA de Pangolin, `https://ia.sylvain.cloud/v1`, clé virtuelle `openpost`
(`tofu/pangolin_config/ai_gateway.tf`, lue dans `terraform_outputs`), modèle
`openai/gpt-4.1-mini` pour tout depuis le 2026-11-24, par le fournisseur
OpenRouter de la passerelle : Anthropic refuse le schéma de l'étape
`options_writer` de la génération de posts (« compiled grammar is too large »,
#535), et `google/gemini-2.5-flash`, essayé en premier, refuse celui de l'étape
`options_director` (« too much branching » : les `enum` du catalogue de
mèmes). GPT-4.1 mini accepte les deux schémas réels de la v7.42.5 (essai
direct sur la passerelle, pas encore dans l'appli). Les prompts, images
comprises, partent donc chez OpenRouter et OpenAI. Repasser `openpost_ai_model` à `claude-haiku-5-5`
une fois #535 corrigé en amont. Clé absente du state : le bloc n'est pas rendu,
l'IA reste éteinte : après l'`apply` de `tofu/pangolin_config` qui crée la clé,
relancer `flip.yml --tags openpost` (le merge déploie avant, sans clé). Les prompts passent par le journal de la passerelle
(90 jours).

Essayé le 2026-11-20 sur la passerelle, avec des requêtes au format de la
v7.42.2 (`response_format: json_schema` strict, `reasoning_effort`, image en
`data:`) :

| Fonction | État | Pourquoi |
|---|---|---|
| Texte alternatif d'une image | marche | image et sortie libre acceptées |
| « Raccourcir avec l'IA » | marche | schéma avec `minLength`/`maxLength` seulement, accepté |
| Génération de posts (page Idées), angles, séries, mèmes, découverte, recyclage | **400** avec Claude et avec Gemini 2.5 Flash, essayé le 2026-11-24 en v7.42.5 ; avec GPT-4.1 mini (modèle en service depuis le 2026-11-24), les deux schémas passent sur la passerelle, mais la génération, les angles, les séries… sont à réessayer dans l'appli | Claude : l'étape `options_director` passe, `options_writer` reçoit « The compiled grammar is too large » : schéma strict trop gros, même pour un seul compte ([getopenpost/openpost#535](https://github.com/getopenpost/openpost/issues/535)). Gemini : `options_director` reçoit « too much branching » (les `enum` du catalogue de mèmes) |
| Décisions de workflow | **400** en v7.42.2 ; rallumées en v7.42.5 (`OPENPOST_WORKFLOWS_AI_ENABLED=true`) | schéma avec `minimum`/`maximum` sur un nombre, passés en `description` depuis la v7.42.5 |

Les deux premières lignes sont déduites du schéma envoyé avec Claude, pas encore
essayées dans l'appli, ni avec GPT-4.1 mini. Le refus vient du point compatible OpenAI d'Anthropic, pas de
Pangolin (qui transmet tel quel) : signalé en amont à OpenPost. À une montée de
version, reprendre le tableau et éteindre les décisions si un schéma est
de nouveau refusé. La v7.42.5 contient « adapt strict response bounds for custom
gateways » (`internal/ai/compatible_schema.go`), qui déplace
`minimum`/`maximum`/`minItems`/`maxItems` dans la `description` du schéma pour
un point d'accès personnalisé : les décisions de workflow sont rallumées avec
elle (2026-11-24). Si une erreur 400 revient dans le journal de la passerelle
(clé `openpost`), repasser `OPENPOST_WORKFLOWS_AI_ENABLED` à `false`. La
génération échoue avec Claude tant que #535 n'est pas corrigé en amont ; avec GPT-4.1 mini, à vérifier dans l'appli. OpenPost
n'enregistre pas le message du fournisseur (ni log ni base) : le journal de
Pangolin ne donne que le code (`AI gateway request usage … statusCode`), le
message s'obtient en rejouant la requête sur la passerelle. Génération d'images
(fal, `FAL_KEY`) : non branchée.

## Mails

Compte Infomaniak partagé (`pangolin_smtp_*`, `OPENPOST_SMTP_*` du `.env`) :
mot de passe oublié, invitations, notifications. Changer `pangolin_smtp_pass` :
relancer aussi `flip.yml --tags openpost`.

## Base de données

Depuis la v8, OpenPost ne tourne plus que sur PostgreSQL : l'image lance son
propre PostgreSQL 17 (`./data/postgres`, processus fils d'OpenPost,
`bundledpg.go`), qui n'écoute que sur un socket Unix du conteneur
(`/tmp/openpost-pg-*`). Rôle et base `openpost`, mot de passe généré dans
`./data/postgres/openpost-password`. Une requête à la main, sur flip :

    docker exec -it openpost sh -c 'PGPASSWORD="$(cat /data/postgres/openpost-password)" psql -h "$(echo /tmp/openpost-pg-*)" -U openpost openpost'

Passage de la v7 (SQLite) à la v9 le 2026-12-03 : au premier démarrage,
OpenPost a importé `data/db/openpost.db` dans PostgreSQL, en a gardé une copie
(`openpost.db.pre-v8-backup`) et l'a renommé `openpost.db.migrated-to-postgres`.
Ces deux fichiers sont le retour arrière vers la v7.45.0 (guide amont
« Upgrade to v8 », « Roll back » : ce qui a été créé depuis n'y est pas, et la
v7 republie les posts échus entre-temps) ; à supprimer une fois la v9 éprouvée.

## Sauvegarde

Borg `openpost` (sous-compte Storage Box de flip) : `data` (médias),
`compose.yaml` et `.env`. La base passe par un `pg_dump` lancé avant borg dans
le conteneur (`openpost_backup_dump_command`, format custom), écrit dans
`data/backup/openpost.dump` ; le dossier vivant `data/postgres` est exclu. Le
`.env` porte `OPENPOST_ENCRYPTION_KEY` (dérivée d'`app_secrets_seed`) : sans
elle, les identifiants des réseaux enregistrés dans la base ne se relisent pas.

Restaurer : remettre `data/` (sans `postgres/`) et le `.env`, démarrer
OpenPost (il crée un PostgreSQL vide et son schéma), puis rejouer le dump et
redémarrer :

    docker exec openpost sh -c 'PGPASSWORD="$(cat /data/postgres/openpost-password)" pg_restore -h "$(echo /tmp/openpost-pg-*)" -U openpost -d openpost --clean --if-exists /data/backup/openpost.dump'
    systemctl --user restart dc@openpost

Pas encore rejoué en vrai sur l'app. Le test de restauration de la CI rejoue le
dump (`apps.json`, `dump_file`) par `pg_restore` dans un PostgreSQL 17 jetable
et exige `users` et `schema_versions` non vides ; il ne prouve pas qu'OpenPost
redémarre dessus.

## Mémoire

Plafond de 1280 Mio, **non mesuré** (à recaler sur `mem_report`) : 768 Mio
avant la v8, relevé pour le PostgreSQL embarqué. ffmpeg tourne dans le
conteneur pour les vidéos.
