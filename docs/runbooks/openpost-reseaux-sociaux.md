# OpenPost (posts.sylvain.cloud) : brancher Facebook, Instagram, TikTok, YouTube, LinkedIn, X et Mastodon, les rebrancher, publication en échec

Procédure, pas un incident. OpenPost tourne sur flip (rôle `openpost`,
`dc@openpost`, [README du rôle](../../ansible/roles/openpost/README.md)). Les
identifiants des réseaux ne sont ni dans SOPS ni dans le dépôt : ils se
saisissent dans l'interface et sont chiffrés dans la base avec
`OPENPOST_ENCRYPTION_KEY`. Ce qui suit est donc à refaire à la main après une
perte de la base sans sauvegarde, ou pour une nouvelle app chez un réseau.
[LinkedIn](#linkedin) et [X](#x) font exception : leurs identifiants vont dans
SOPS, posés par le rôle (LinkedIn y est, X pas encore). [Mastodon](#mastodon) n'a pas d'app à créer.

Deux espaces de travail dans OpenPost : **Test** (la page Facebook et le
compte Instagram de test) et **Personnel** (LinkedIn, Bluesky, dev/null,
Mastodon, X). Vérifier lequel est ouvert, en haut à gauche, avant de
connecter un compte.

## Une publication échoue : premier réflexe

Journal, sur flip (jamais par `flip.internal`, voir
[flip-injoignable.md](flip-injoignable.md)) :

```bash
docker logs --since 15m openpost
```

Il nomme l'opération, le code HTTP et le code d'erreur de Meta, sans jeton ni
contenu. Ensuite, la table « Si ça ne marche pas » du réseau concerné
([Facebook et Instagram](#si-ca-ne-marche-pas-facebook-instagram),
[TikTok](#si-ca-ne-marche-pas-tiktok), [YouTube](#si-ca-ne-marche-pas-youtube),
[LinkedIn](#si-ca-ne-marche-pas-linkedin), [X](#si-ca-ne-marche-pas-x)).

```mermaid
flowchart TD
    A[Publication en échec ou compte à reconnecter] --> B[docker logs --since 15m openpost sur flip]
    B --> C{Réseau}
    C -->|Facebook, Instagram| D[Table Facebook et Instagram :<br>redirect, page cochée, scopes, jeton révoqué]
    C -->|TikTok, YouTube| E[Tables TikTok, YouTube :<br>domaine vérifié, jeton de 7 jours]
    C -->|LinkedIn, X| F[Tables LinkedIn, X :<br>clés dans le .env, crédits, jeton de 2 mois]
    C -->|Mastodon| G[Reconnecter : section Mastodon]
    D --> H{Texte passe, image non ?}
    H -->|oui| I[curl -sI sur /media/uuid : doit répondre 401 d'OpenPost]
```

### Après une restauration

La sauvegarde Borg `openpost` porte la base et le `.env` : les identifiants de
l'app et les connexions (page, compte Instagram) reviennent avec eux. Si la clé
`OPENPOST_ENCRYPTION_KEY` a changé (`app_secrets_seed` différent), la base ne
se relit plus : refaire les étapes 2 et 3 de Facebook et la partie
« OpenPost » d'Instagram, de TikTok et de YouTube ; les apps chez Meta, TikTok
et Google, elles, n'ont pas bougé.

## État des réseaux

| Réseau | État |
|---|---|
| Facebook (une page) | branché |
| Instagram (compte professionnel lié à cette page, même app Meta) | branché |
| LinkedIn (profil) | branché |
| Mastodon (`@sylvain@bdx.town`) | branché |
| X | app créée, pas encore connecté (clés OAuth 2.0 à poser, crédits à acheter) |
| TikTok, YouTube | écrits d'après les guides amont, **pas encore essayés** : ce qui y est marqué « à confirmer » se corrige au premier branchement, et cette ligne s'en va |

Guides amont, à relire si un écran ne correspond plus :
<https://openpo.st/docs/self-hosting/integrations/facebook>,
<https://openpo.st/docs/self-hosting/integrations/instagram>,
<https://openpo.st/docs/self-hosting/integrations/tiktok>,
<https://openpo.st/docs/self-hosting/integrations/youtube>,
<https://openpo.st/docs/self-hosting/integrations/linkedin>,
<https://openpo.st/docs/self-hosting/integrations/x>,
<https://openpo.st/docs/self-hosting/integrations/mastodon>.

## Ce qu'il faut avoir (Facebook, Instagram)

- Un compte développeur Meta (<https://developers.facebook.com/apps/>), celui
  du profil Facebook qui administre la page.
- Une **page** Facebook : OpenPost ne publie pas sur un profil personnel.
- Le rôle administrateur de l'instance OpenPost (le premier compte créé).

## 1. L'app Meta

1. Créer une app (ou ouvrir celle qui existe) avec le produit
   **Facebook Login**.
2. **Facebook Login → Settings → Valid OAuth Redirect URIs** :

   ```text
   https://posts.sylvain.cloud/api/v1/accounts/facebook/callback
   ```

3. Permissions demandées par OpenPost, à ajouter à l'app :

   | Permission | Sert à |
   |---|---|
   | `pages_show_list` | lister les pages du profil |
   | `pages_manage_posts` | publier |
   | `pages_read_engagement` | lire la page et ses publications |
   | `pages_read_user_content` | commentaires |
   | `pages_manage_engagement` | répondre aux commentaires |
   | `pages_manage_metadata` | conversations Messenger |
   | `pages_messaging` | demandée même si les messages restent coupés |
   | `business_management` | pages rangées dans un portefeuille d'entreprise |

4. **App settings → Basic** : relever l'**App ID** et l'**App Secret**.

L'app reste en **mode développement**, sans revue Meta : seuls les comptes qui
ont un rôle sur l'app (son créateur en est administrateur) peuvent se
connecter et publier. Cela suffit pour le foyer tant que c'est le même profil
qui gère les pages ; quelqu'un d'autre s'ajoute dans **App roles**.

## 2. L'app dans OpenPost

1. **Settings → Instance → Configuration → Provider apps**, choisir
   **Facebook**.
2. Saisir l'App ID, l'App Secret et la même URL de redirection, au caractère
   près.
3. Enregistrer. Si Facebook reste grisé dans l'espace de travail, redémarrer
   sur flip :

   ```bash
   systemctl --user restart dc@openpost
   ```

## 3. Connecter la page

1. **Settings → Workspace → Social accounts → Facebook**.
2. Se connecter avec le profil qui gère la page, accorder les permissions
   **en cochant la page** dans l'écran de Meta.
3. Choisir la page proposée.

## Vérification

1. Publier tout de suite un court message **texte** sur la page : statut
   « publié » dans OpenPost, message visible sur la page.
2. Puis une **image** : Meta télécharge le fichier depuis
   `https://posts.sylvain.cloud/media/<uuid>` par un lien signé, d'où le
   passage de `/media/*` hors SSO et hors filtre FR/DE
   (`tofu/pangolin_config/website_openpost.tf`).
3. Supprimer les deux publications de test sur la page.

## Instagram, par la page Facebook

Même app Meta, mêmes App ID et App Secret : Instagram passe par « Continue
with Facebook », pas par le login Instagram direct (autre produit Meta, autres
identifiants, non utilisé ici).

### Le compte Instagram

1. Compte **professionnel** (Entreprise ou Créateur), un compte personnel est
   refusé : dans l'app, ☰ → Type de compte et outils → Passer à un compte
   professionnel. Le profil affiche ensuite « Tableau de bord professionnel ».
2. Un compte créé depuis un autre compte Instagram partage sa connexion et
   **n'a pas de mot de passe** : lui en créer un (☰ → Espace Comptes → Mot de
   passe et sécurité), Meta le demande à l'étape suivante.
3. Le lier à la page : sur Facebook, en tant que la page, Paramètres →
   **Comptes liés** → Instagram → Connecter un compte. Vérifier que c'est bien
   ce compte qui y figure, pas le compte Instagram personnel.

### L'app Meta

1. **Cas d'usage** → ajouter « Gérer les messages et le contenu sur
   Instagram » → Personnaliser → **API setup with Facebook login**.
2. Y ajouter **toutes** les permissions ci-dessous. OpenPost les demande d'un
   bloc à la connexion ; une seule absente de l'app et Meta refuse tout
   (« Invalid Scopes: … », vécu avec les deux dernières).

   | Permission | Sert à |
   |---|---|
   | `instagram_basic` | lire le compte |
   | `instagram_content_publish` | publier |
   | `instagram_manage_comments` | commentaires (coupés, mais demandée) |
   | `instagram_manage_messages` | messages (coupés, mais demandée) |
   | `instagram_manage_insights` | statistiques (coupées, mais demandée) |
   | `pages_show_list`, `pages_read_engagement`, `pages_read_user_content`, `pages_manage_metadata`, `business_management` | déjà là pour Facebook |

3. **Facebook Login → Settings → Valid OAuth Redirect URIs**, en plus de
   celle de Facebook :

   ```text
   https://posts.sylvain.cloud/api/v1/accounts/instagram/callback
   ```

### OpenPost

1. **Provider apps** → **Instagram** (pas « Instagram (direct login) ») : App
   ID, App Secret, l'URL ci-dessus. Enregistrer, puis
   `systemctl --user restart dc@openpost` sur flip.
2. **Social accounts → Instagram → Continue with Facebook**. Sur l'écran de
   Meta, cocher la page **et** le compte Instagram (« Modifier l'accès » si
   Meta ressert le choix fait pour Facebook).
3. Vérification : publier une **image JPEG** avec une courte légende
   (Instagram refuse un post sans média), la voir sur le compte, la supprimer.

## Instagram, compte personnel : non

Regardé pour le compte Instagram personnel de Sylvain (privé, de
type personnel), et laissé tel quel :

- L'API d'Instagram ne connaît que les comptes **professionnels** (Entreprise
  ou Créateur), par l'une ou l'autre méthode d'OpenPost. Il n'existe plus
  d'API pour un compte personnel.
- Un compte professionnel est forcément **public** : le passer en Créateur
  rend toutes les publications visibles et accepte les demandes d'abonnement
  en attente. C'est ce qui a fait renoncer.
- Sans page Facebook, il faudrait le login Instagram direct (« API setup with
  Instagram login »). L'app Meta `openpost-f` est trop récente pour l'avoir :
  elle ne propose que « API setup with Unified login », qui exige de rattacher
  l'app à un portefeuille business et passe par un `config_id` (guide amont,
  non vérifié de bout en bout, issue #495 d'OpenPost), et « avec la connexion
  Facebook », celle en service.
- Par la connexion Facebook, une page ne porte qu'**un** compte Instagram et
  la page actuelle porte déjà le sien : il faudrait une seconde page.

Si la décision change : passer le compte en Créateur (instagram.com,
Paramètres → Type de compte et outils), créer une page Facebook pour lui, les
lier ([Le compte Instagram](#le-compte-instagram), étapes 2 et 3), puis **Social
accounts → Instagram → Continue with Facebook** en cochant cette page et ce
compte. Rien à changer dans l'app Meta ni dans OpenPost.

## TikTok

Sans audit de TikTok, la **publication directe reste privée** : visibilité
« moi uniquement », compte passé en privé au moment de publier. TikTok
n'accorde pas l'audit à une app qui ne publie que sur les comptes de sa propre
équipe (*Content Sharing Guidelines*) : ne pas compter dessus. Le mode
**Upload** est la voie du foyer : la vidéo arrive dans la boîte de réception
de l'app TikTok, où l'on termine la publication (visibilité choisie là : à
confirmer).

### L'app TikTok

1. Avec un compte TikTok for Developers,
   <https://developers.tiktok.com/apps/> : créer une app, puis un **Sandbox**
   dedans (Client Key à lui, pas de revue ; le guide amont ne parle pas de
   sandbox : qu'il permette la vérification du domaine ci-dessous est à
   confirmer, sinon reprendre sur l'app elle-même).
2. Produits **Login Kit** et **Content Posting API** (« Direct Post » activé).
3. Login Kit, plateforme Web, Redirect URI :

   ```text
   https://posts.sylvain.cloud/api/v1/accounts/tiktok/callback
   ```

4. Les six scopes qu'OpenPost demande d'un bloc :

   | Scope | Sert à |
   |---|---|
   | `user.info.basic` | identité, nom affiché, avatar |
   | `video.publish` | publication directe |
   | `video.upload` | envoi dans la boîte de réception |
   | `user.info.profile` | nom d'utilisateur |
   | `user.info.stats`, `video.list` | statistiques, rapprochement des vidéos publiées |

   Si le sandbox refuse les trois derniers (API Display, à confirmer) : poser
   `OPENPOST_DISABLE_TIKTOK_DISPLAY_API=true` dans le `.env` du rôle
   (`ansible/roles/openpost/templates/env.j2`, non câblé à ce jour) ; OpenPost
   ne demande alors que les trois premiers.
5. **Sandbox settings → Target users** : ajouter le compte TikTok qui publiera.
6. Relever la **Client Key** et le **Client Secret** du sandbox.

### La preuve de propriété du domaine

OpenPost remet à TikTok une URL `https://posts.sylvain.cloud/media/<uuid>` à
venir chercher (`PULL_FROM_URL`) : TikTok exige que le domaine soit vérifié.
La vérification par fichier (préfixe d'URL) est impossible, OpenPost ne sert
rien d'autre que ses médias sous `/media/` : passer par le DNS.

1. Dans l'app, **URL properties → Verify → Domain** : `sylvain.cloud`
   (l'apex couvre `posts.` : à confirmer).
2. TikTok donne une valeur `tiktok-developers-site-verification=…` : un
   enregistrement TXT à l'apex dans `tofu/dns`, sur le modèle de
   `search_console.tf`, en PR, puis `tofu apply` du module.
3. « Verify » chez TikTok. L'enregistrement reste en place ensuite.

### OpenPost

1. **Settings → Instance → Configuration → Provider apps** → **TikTok** :
   Client Key, Client Secret, la même URL de redirection. Enregistrer ; TikTok
   grisé dans l'espace de travail : `systemctl --user restart dc@openpost` sur
   flip.
2. **Settings → Workspace → Social accounts → TikTok**, accorder les
   permissions.
3. Vérification : une courte vidéo en mode **Upload**, attendue dans la boîte
   de réception de l'app TikTok ; puis une en **Direct Post**, compte en
   privé, attendue en « moi uniquement ». Les supprimer.

### Si ça ne marche pas (TikTok)

| Symptôme | Vérifier |
|---|---|
| Échec à la connexion | URL de redirection identique des deux côtés ; scope demandé absent de l'app ; compte absent des *Target users* du sandbox |
| TikTok ne récupère pas le média (`url_ownership_unverified`) | domaine vérifié dans *URL properties* ; `curl -sI https://posts.sylvain.cloud/media/00000000-0000-4000-8000-000000000000` depuis l'extérieur répond `401` d'OpenPost, pas la page de connexion de Pangolin ni un `403` |
| Publication refusée ou privée | app non auditée : compte en privé et visibilité « moi uniquement » en Direct Post ; scope ajouté depuis : reconnecter le compte |

## YouTube

Rien dans le dépôt, pas de DNS : OpenPost envoie le fichier lui-même. Tant que
le projet Google n'a pas passé l'audit de l'API YouTube, les vidéos envoyées
par l'API restent **privées** (projets créés après le 2020-07-28), sans doute
verrouillées ainsi dans YouTube Studio (à confirmer). L'audit est un
formulaire à part chez Google, à demander si l'essai convainc.

### Le projet Google

1. Avec le compte Google propriétaire de la chaîne (ou un autre, la chaîne
   se choisit à la connexion), <https://console.cloud.google.com/> : créer un
   projet.
2. **APIs & Services → Library** : activer **YouTube Data API v3** et
   **YouTube Analytics API**.
3. **Google Auth Platform** : écran de consentement, audience **External**,
   nom de l'app et e-mail de contact, domaine autorisé `sylvain.cloud`, le
   compte Google de la chaîne en **test user**.
4. **Data Access** : les cinq scopes qu'OpenPost demande d'un bloc.

   ```text
   https://www.googleapis.com/auth/youtube.readonly
   https://www.googleapis.com/auth/yt-analytics.readonly
   https://www.googleapis.com/auth/youtube.upload
   https://www.googleapis.com/auth/youtube
   https://www.googleapis.com/auth/youtube.force-ssl
   ```

5. **Clients** : un **OAuth client ID** de type **Web application**,
   Authorized redirect URI :

   ```text
   https://posts.sylvain.cloud/api/v1/accounts/youtube/callback
   ```

6. Relever le **Client ID** et le **Client Secret**.

En « Testing », Google révoque la connexion au bout de **7 jours** : il faut
reconnecter la chaîne. Passer l'app en **In production** sans demander la
vérification garde l'écran « app non vérifiée » mais le jeton ne périme plus
(à confirmer).

### OpenPost

1. **Provider apps** → **YouTube** : Client ID, Client Secret, la même URL de
   redirection. Enregistrer ; YouTube grisé :
   `systemctl --user restart dc@openpost` sur flip.
2. **Social accounts → YouTube** : le compte Google propriétaire de la
   chaîne, passer l'écran « app non vérifiée », choisir la chaîne.
3. Vérification : une courte vidéo en **Private**, « Made for kids » sur
   **No** ; statut « publié » dans OpenPost, vidéo dans YouTube Studio. Y
   essayer de la passer en public : c'est ce qui dit si l'audit est
   indispensable. La supprimer.

Une publication programmée par YouTube (`publish_at`) part en **Private** avec
une date RFC 3339 ; OpenPost l'annonce publiée dès l'envoi terminé.

### Si ça ne marche pas (YouTube)

| Symptôme | Vérifier |
|---|---|
| Google bloque le consentement | compte dans les *test users* ; les cinq scopes dans *Data Access* |
| Aucune chaîne proposée | le compte Google choisi possède la chaîne |
| Envoi en échec, ou vidéo restée privée | YouTube Data API v3 activée ; projet non audité : privé seulement |
| « redirect_uri_mismatch » | URL identique chez Google et dans OpenPost |
| « Reconnecter le compte » chaque semaine | app en « Testing » : jeton de 7 jours |

## LinkedIn

Le **profil personnel** se branche tout de suite
(produits en libre-service) ; les **pages d'entreprise** demandent l'accès
« Community Management API », que LinkedIn approuve à la main et seulement sur
une app sans autre produit : d'où deux apps.

| | App « OpenPost » | App « OpenPost Pages » |
|---|---|---|
| Sert à | publier sur le profil | publier sur les pages, une fois approuvée |
| Réglages | <https://www.linkedin.com/developers/apps/266754818/auth> | <https://www.linkedin.com/developers/apps/266759747/products> |
| Produits | « Sign In with LinkedIn using OpenID Connect », « Share on LinkedIn » | aucun avant l'approbation |
| État | profil connecté | demande à déposer (mail professionnel à valider) |

Les deux sont rattachées à la page LinkedIn « Sylvain homelab »
(<https://www.linkedin.com/company/146999613>), créée pour ça : LinkedIn exige
une page par app, et qu'elle « vérifie » l'app avant toute demande d'accès
(irréversible ; fait pour « OpenPost Pages »). La page ne sert à rien d'autre.

### L'app LinkedIn (profil)

À refaire seulement si l'app est perdue.

1. <https://www.linkedin.com/developers/apps/new> : nom, la page LinkedIn, un
   logo carré (obligatoire), accepter les conditions de l'API.
2. Onglet **Products** : « Request access » sur « Share on LinkedIn » et sur
   « Sign In with LinkedIn using OpenID Connect » (accordés aussitôt).
3. Onglet **Auth** → *Authorized redirect URLs* :

   ```text
   https://posts.sylvain.cloud/api/v1/accounts/linkedin/callback
   ```

   Les scopes affichés dessous : `openid`, `profile`, `email`,
   `w_member_social`.

### OpenPost

Rien à saisir dans l'interface : le rôle pose les identifiants dans le `.env`
(`LINKEDIN_CLIENT_ID`, `LINKEDIN_CLIENT_SECRET`) et
`OPENPOST_DISABLE_LINKEDIN_THREAD_REPLIES=true`, sans lequel OpenPost demande
`w_member_social_feed`, que l'app n'a pas : la connexion échoue.

1. **Client ID** (onglet Auth de l'app) : clé SOPS
   `openpost_linkedin_client_id`. Public, mais gitleaks le refuse dans ce
   dépôt.
2. **Client Secret** (même onglet) : clé SOPS
   `openpost_linkedin_client_secret`. Les deux se posent depuis la racine du
   dépôt (`docs/conventions/secrets.md` pour les deux commits) :

   ```bash
   sops set secrets/ansible.sops.yaml '["openpost_linkedin_client_id"]' '"…"'
   sops set secrets/ansible.sops.yaml '["openpost_linkedin_client_secret"]' '"…"'
   ```

3. `ansible-playbook flip.yml --tags openpost` (le merge le fait).
4. **Settings → Workspace → Social accounts → LinkedIn**, accepter chez
   LinkedIn, choisir le profil.
5. Vérification : un texte court, publié tout de suite, vu sur le profil ; le
   supprimer.

Le jeton d'accès dure 2 mois (réglage de l'app) : reconnecter le compte quand
OpenPost le signale.

Changer le secret (« Generate a new Client Secret » dans l'onglet Auth) :
étapes 2 et 3, puis `last_rotated` dans `secrets/secrets-rotation.yaml`. Les
comptes connectés le restent.

### Les pages d'entreprise

1. App « OpenPost Pages », onglet **Products** → « Community Management API »
   → « Request access » : LinkedIn demande une adresse e-mail professionnelle,
   y envoie un code, puis un formulaire (non vu à ce jour : à compléter ici).
2. Une fois l'accès accordé, ajouter à l'app la même URL de redirection, puis
   basculer OpenPost sur elle : son Client ID et son secret dans les deux clés SOPS, et dans
   `env.j2` :

   ```text
   OPENPOST_LINKEDIN_AUTH_MODE=community_management
   OPENPOST_LINKEDIN_ORGANIZATIONS_ENABLED=true
   OPENPOST_DISABLE_LINKEDIN_THREAD_REPLIES=false
   ```

3. **Reconnecter le compte** : changer d'app change l'identité du membre, les
   jetons de l'ancienne ne se reprennent pas. Le profil et les pages dont le
   compte est administrateur sont alors proposés, un compte OpenPost chacun.

Palier « Development » : 500 appels par app et 100 par membre sur 24 h.

### Si ça ne marche pas (LinkedIn)

| Symptôme | Vérifier |
|---|---|
| Erreur de redirection | URL identique, au caractère près, dans l'onglet Auth et `https://posts.sylvain.cloud` |
| Scope refusé à la connexion | `OPENPOST_DISABLE_LINKEDIN_THREAD_REPLIES=true` dans `/opt/apps/openpost/.env` sur flip ; les deux produits toujours dans l'onglet Products |
| LinkedIn grisé dans l'espace de travail | la clé SOPS est-elle arrivée : `grep -c '^LINKEDIN_CLIENT_' /opt/apps/openpost/.env` sur flip répond 2 ; sinon relancer le playbook |
| Pas de page proposée | app « OpenPost Pages » approuvée et en service, `OPENPOST_LINKEDIN_ORGANIZATIONS_ENABLED=true`, compte administrateur de la page |

## X

L'API de X est **payante à l'usage** (« Pay Per
Use ») : sans crédits achetés dans la console, rien ne se publie. OpenPost
estime un post à 0,015 $, et à 0,20 $ s'il contient un lien (ses valeurs par
défaut, à recouper avec la console). Il n'arrête **rien** de lui-même : son
plafond mensuel ne vaut que pour son édition hébergée (`main.go`, v9.32.0). La
seule limite est le solde de crédits : en acheter peu, sans recharge
automatique.

### Le compte développeur et l'app

Console : <https://console.x.com>, compte développeur « homelab », ouvert avec
le compte X de Sylvain (accord « Developer PPU Pilot Agreement » accepté).

1. **Applications → Créer une app** : `openpost-sylvain-cloud`, projet
   « Default Project », environnement **Production** (« Development » est
   plein : trois vieilles apps, laissées telles quelles). La console affiche
   alors **une seule fois** la « Clé Consommateur », la « Secret Key » et un
   Bearer Token (inutiles ici : voir l'étape 2 pour l'ID et le secret OAuth 2.0).
2. Sur l'app, **Paramètres d'authentification de l'utilisateur →
   Configurer** : permissions **Lire et écrire** (pas les messages directs),
   type « Application Web », URL de rappel :

   ```text
   https://posts.sylvain.cloud/api/v1/accounts/x/callback
   ```

   et `https://posts.sylvain.cloud` en site web. Vérifier après
   enregistrement que la ligne « Jeton d'accès » de l'onglet *Keys & Tokens*
   dit bien « Lire et écrire ». Garder l'**ID client** et le **Secret client**
   OAuth 2.0 affichés à ce moment (le secret une seule fois ; perdu, il se
   régénère dans *Keys & Tokens*). La « Clé Consommateur » et la « Secret Key »
   (OAuth 1.0a) ne servent plus : X retire OAuth 1.0a en 2027 (le 31 janvier
   d'après OpenPost, le 31 mars d'après la doc de X).
3. **Facturation → Crédits** : acheter des crédits (à la main, jamais par un
   agent).

### OpenPost

Comme LinkedIn, rien à saisir dans l'interface. Les deux clés SOPS
`openpost_x_oauth2_client_id` et `openpost_x_oauth2_client_secret` sont rendues
en `X_OAUTH2_CLIENT_ID` et `X_OAUTH2_CLIENT_SECRET` :

```bash
sops set secrets/ansible.sops.yaml '["openpost_x_oauth2_client_id"]' '"…"'
sops set secrets/ansible.sops.yaml '["openpost_x_oauth2_client_secret"]' '"…"'
sops unset secrets/ansible.sops.yaml '["openpost_x_api_key"]'
sops unset secrets/ansible.sops.yaml '["openpost_x_api_key_secret"]'
```

Dans `secrets/secrets-rotation.yaml`, même commit : renommer les deux entrées
`openpost_x_api_key*` comme les clés ; `last_rotated` au jour même sur le
secret seulement (l'ID client est de genre `identifier`, sans date). Pousser
`secrets/`, bump du sous-module dans une PR, puis `ansible-playbook flip.yml
--tags openpost` à la main (un bump de `secrets/` ne déploie rien).

Dans l'espace **Personnel** : **Comptes → X → Connecter**, autoriser chez X. Un
texte court, sans lien, pour vérifier ; le supprimer.

Secret perdu ou à changer : le régénérer dans *Keys & Tokens*, `sops set`, le
playbook, `last_rotated` dans `secrets/secrets-rotation.yaml`, puis reconnecter
le compte.

### Si ça ne marche pas (X)

| Symptôme | Vérifier |
|---|---|
| X grisé, « Configuration requise » | `grep -c '^X_OAUTH2_CLIENT_' /opt/apps/openpost/.env` sur flip répond 2 ; sinon les clés SOPS ou le playbook |
| Échec à l'autorisation | URL de rappel identique ; ce sont bien l'ID client et le Secret client OAuth 2.0, pas la « Clé Consommateur » ; app de type « Application Web » |
| Connecté mais publication refusée | solde de crédits dans la console ; permission repassée à « Lire » : la corriger puis reconnecter |

## Mastodon

Pas d'app développeur ni de secret : OpenPost s'enregistre lui-même auprès du
serveur. Compte visé : `@sylvain@bdx.town`, espace **Personnel**.

1. **Comptes → Mastodon → Connecter → Continuer vers Mastodon**, adresse du
   serveur `bdx.town`, **Connecter**.
2. bdx.town demande d'approuver l'app « OpenPost » (lecture et écriture), puis
   le **code à deux facteurs** du compte, et affiche un code d'autorisation
   (bdx.town n'est pas un Mastodon d'origine : pas de retour automatique vers
   OpenPost).
3. De retour dans OpenPost, même dialogue, bouton **Code** : coller le code,
   **Connecter le compte**.
4. Vérification : un pouet court, le voir sur bdx.town, le supprimer.

**Défaut d'OpenPost v7.42.2** (corrigé en amont dans la
v7.42.5, « resolve instance URL before exchange readiness » ; l'image est
en v9.32.0 sur flip au 25/12/2026 (`docker ps`), le contournement ne devrait plus
servir ; non essayé depuis : à vérifier au prochain compte Mastodon) : l'étape 3 répond « provider operation is not ready:
needs_configuration » (409 sur `/api/v1/accounts/mastodon/exchange` dans les
logs du conteneur). La page envoie le serveur sans `https://` (`bdx.town`),
alors qu'OpenPost l'a enregistré sous `https://bdx.town` ; le saisir avec
`https://` n'y change rien, l'interface l'enlève. Contournement, sur la page où
l'on colle le code, dans la console du navigateur, puis recharger la page :

```js
localStorage.setItem('oauth_fediverse_instance_url', 'https://bdx.town')
```

Le code d'autorisation ne sert qu'une fois : après un échec, reprendre à
l'étape 1. Relancer l'étape 1 dans un autre onglet efface la clé : la reposer
juste avant de coller le code. Signalé en amont
(<https://github.com/getopenpost/openpost/issues/514>) : à retirer d'ici quand
une version corrige.

Le compte a été connecté, code collé à la main. Le contournement
avait été vérifié par un appel à l'API avec un faux code ; il n'est pas établi
qu'il était encore en place au moment de la connexion aboutie (clé effacée
entre-temps par une relance de l'étape 1).

L'accès se retire côté serveur dans les préférences du compte, applications
autorisées.


## Si ça ne marche pas (Facebook, Instagram)

| Symptôme | Vérifier |
|---|---|
| Erreur de redirection chez Meta | l'URL est identique dans Meta et dans OpenPost (pas de `/` final, `https`, `facebook` ou `instagram` dans le chemin) |
| Aucune page proposée | le profil connecté administre la page ; la page a été cochée pendant le consentement (sinon : retirer l'app dans les « intégrations professionnelles » du profil Facebook et recommencer) ; page d'un portefeuille d'entreprise : contrôle total exigé |
| Un autre membre du foyer ne peut pas se connecter | app en mode développement : lui donner un rôle dans **App roles**, il accepte l'invitation |
| Le texte passe, pas l'image | `curl -sI https://posts.sylvain.cloud/media/00000000-0000-4000-8000-000000000000` depuis l'extérieur doit répondre `401` d'OpenPost, pas la page de connexion de Pangolin ni un `403` (règle `/media/*` de Pangolin) |
| Connecté, publication refusée | l'erreur de Meta est dans le journal ; permission retirée ou ajoutée depuis : déconnecter et reconnecter la page |
| Instagram : « Invalid Scopes: … » chez Meta | les permissions nommées manquent à l'app : les ajouter au cas d'usage Instagram, relancer la connexion (rien à redémarrer). Introuvables dans la liste : app récente sous « Unified login », il faut un `config_id` (guide amont, non essayé ici) |
| Instagram : « exige un compte Business ou Créateur lié à une Page Facebook » | Meta ne renvoie aucun compte rattaché aux pages. Dans l'[explorateur de l'API Graph](https://developers.facebook.com/tools/explorer/), `me/accounts?fields=name,instagram_business_account` : page sans `instagram_business_account` = compte pas professionnel ou pas lié à la page ; avec = il n'a pas été coché au consentement (« Modifier l'accès », ou retirer l'app des intégrations professionnelles du profil, ce qui débranche aussi la page Facebook) ; page absente = accès à la page, portefeuille d'entreprise |
| Instagram montre le post, OpenPost annonce un échec | **ne pas republier** : OpenPost revérifie seul le conteneur déjà créé |
| Tout marchait, puis « reconnecter le compte » | jeton révoqué (mot de passe Facebook changé, app retirée du profil) : refaire l'étape 3 (Instagram : « Continue with Facebook ») |
