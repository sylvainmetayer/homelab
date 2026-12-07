# 0016. Login unifié : Authelia comme fournisseur OIDC, de Pangolin et des applis

- **Statut** : remplacée par [0030](0030-pocket-id-fournisseur-identite-pilote.md) (Pocket ID, pilote le 2026-11-05, adopté le 2026-11-07) ; la raison des rejets reste la référence
- **Date** : 2026-10-29

## Contexte

On se connecte deux fois : au mur SSO de Pangolin (comptes internes), puis au compte local de l'appli.

- Pangolin `ee-1.25.3` délègue son login à un IdP OIDC ([doc](https://docs.pangolin.net/manage/identity-providers/add-an-idp)) ; le provider 1.6.1 le déclare (`pangolin_idp`, `pangolin_idp_org`, `role_mapping`).
- Plusieurs rôles par utilisateur exigent une clé EE (gratuite en usage perso). Le compte interne n'est jamais relié à l'IdP ; les rôles sont réécrits à chaque login.
- Support par appli : [login-unifie-applis.md](../login-unifie-applis.md).

Exigence ajoutée : passkeys **et** un login classique, mot de passe + TOTP (ou clé WebAuthn en second facteur), pour un appareil sans passkey, un second utilisateur, la récupération.

Contraintes de place : l'IdP ne peut pas être derrière le mur qu'il sert. Candidate : la VM Pangolin (CX23, 2 vCPU / 4 Gio partagés avec Pangolin, Traefik, CrowdSec), SQLite ou petit Postgres, sauvegardé par borgmatic.

## Comparatif

Douze IdP comparés le 2026-10-29 (versions, GHSA, RAM, Tofu, guide Pangolin : relevés dans l'historique git). Notes sur 30 de la shortlist (login voulu, poids sur la VM Pangolin, code, sécurité et santé, Pangolin, confort) : Authelia 25, Authelia + LLDAP 24, Pocket ID 22, VoidAuth 21, Keycloak 21 mais hors VM Pangolin, Kanidm 18. Les rejets sont ci-dessous.

## Décision

**Authelia 4.39** sur la **VM Pangolin**.

- **Hébergement** : `id.sylvain.cloud` par un routeur Traefik du rôle `pangolin` (le mur ne peut pas le protéger). Ni filtre FR/DE ([0002](0002-pangolin-seule-entree-publique.md)) ni moniteur généré : exception assumée, moniteur déclaré à part. SQLite sauvegardée par `sqlite3 .backup` dans le borgmatic de Pangolin ; pas d'automerge Renovate.
- **Facteurs** : passkey (`enable_passkey_login`) puis mot de passe, ou mot de passe + TOTP ou clé WebAuthn ; tous les clients en `two_factor`.
  - Le mode passkey seul (`experimental_enable_passkey_uv_two_factors`) n'est pas supporté par Authelia : pas activé.
  - Si le mot de passe après un passkey exige lui aussi une option expérimentale (`experimental_enable_passkey_upgrade`, à confirmer), le passkey ne sert qu'en second facteur WebAuthn.
- **Comptes et clients** : utilisateurs dans le fichier YAML (deux comptes), hachés depuis SOPS et rendus par Ansible ; clients OIDC dans la config Ansible (aucun provider Tofu n'existe) ; côté Pangolin, `pangolin_idp` reste en Tofu. Reset et changement de mot de passe désactivés dans l'UI (Ansible écraserait le fichier). SMTP Infomaniak pour le code qui vérifie l'identité à l'enrôlement d'un TOTP ou d'une clé.
- **Groupes** dans l'ID token par une `claims_policy` (Authelia 4.39 ne les y met plus par défaut ; « claims hydration » de son guide Pangolin).
- **Mur Pangolin** délégué : groupes → rôles par appli, **plus** `jellyfin` et `Admin` ; un admin interne gardé en secours ; comptes Flip internes.
- **Applis** : OIDC natif là où le **login local reste en secours**. Pilote **Homebox** (inscription fermée de [0014](0014-homebox.md) à concilier) ; BookStack et FreshRSS (OIDC exclusif) en dernier ; chemins des clients mobiles inchangés.

## Alternatives écartées

- **Pocket ID** : passkeys seuls par conception, TOTP refusé (#937) ; repli par code de login par e-mail, donc la boîte mail ouvre tout ; 17 GHSA depuis 2025, dont 6 high/critical (refresh token contournant les groupes, CSRF créant un admin). Reste le plus simple si l'exigence tombe.
- **VoidAuth** : coche tout, mais un mainteneur, dix-huit mois d'âge, faille critical en 2026-09. À revoir dans un an.
- **LLDAP** devant Authelia : à ajouter si un second utilisateur doit gérer son mot de passe seul ; un service de plus pour deux comptes.
- **Kanidm** : pas de reset par e-mail, TLS imposé, réglage en CLI.
- **Rauthy** : pas de TOTP (à confirmer), un mainteneur. **Tinyauth** : ni passkey ni WebAuthn.
- **Keycloak** (~1,3 Gio), **Authentik**, **Zitadel**, **Logto** : Postgres et trop lourds pour la VM Pangolin. Sur la VM docker, l'IdP serait derrière Pangolin (ressource `sso = false`) et sa panne fermerait aussi le mur des applis du Pi et de flip.
- **Casdoor** : CVE non publiées sur son dépôt (à confirmer), éditeur peu transparent.

## Conséquences

- Un passkey suivi du mot de passe, ou mot de passe + TOTP, ouvre tout. Panne d'Authelia : admin interne Pangolin et logins locaux.
- Pas d'UI d'admin : un compte ou un client de plus passe par une PR, un mot de passe oublié se refait par Ansible.
- Comptes Pangolin à recréer ; secrets clients en SOPS (hachés pbkdf2 dans la config), Wishlist et Beszel compris : seul leur côté appli est saisi dans l'UI.
- À vérifier d'abord : la RAM et la clé EE.

## Liens

- [Authelia : passkeys](https://www.authelia.com/configuration/second-factor/webauthn/),
  [notes 4.39](https://github.com/authelia/authelia/blob/master/docs/content/blog/release-notes-4.39/index.md),
  [client Pangolin](https://www.authelia.com/integration/openid-connect/clients/pangolin/)
- [Pocket ID : méthodes de connexion](https://pocket-id.org/docs/guides/sign-in-methods),
  [#937](https://github.com/pocket-id/pocket-id/issues/937)
- [VoidAuth : MFA et groupes](https://github.com/voidauth/voidauth/tree/main/docs)
- [Pangolin : IdP](https://docs.pangolin.net/manage/identity-providers/add-an-idp),
  [login-unifie-applis.md](../login-unifie-applis.md)
