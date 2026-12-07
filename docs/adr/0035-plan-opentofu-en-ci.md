# 0035. Plan et apply OpenTofu en CI (#704) : plan de dérive de `pangolin_config` sur `main`, pas d'apply

- **Statut** : rejetée (les jetons d'admin iraient chez GitHub)
- **Date** : 2026-11-12, rejetée le 2026-11-13

## Contexte

Plan et apply d'OpenTofu se font à la main ou par un agent (`pangolin-config-plan`). La CI ne fait que `fmt`, `validate` et `tofu test` mocké, sans secret. Dépôt **public** : logs et commentaires de PR lisibles par tous. [0024](0024-deploiement-au-merge.md) avait écarté « Tofu en CI » le 2026-11-04 ; cet ADR rouvre la question, restreinte au plan de dérive.

Constats :

- **Secrets des modules** : dix modules sur douze lisent `secrets/secrets.sops.yaml` par `data "sops_file"`, dont la CI n'est pas destinataire : la lui donner, c'est lui donner la clé age du fichier racine, donc tous les jetons en lecture-écriture. `pangolin_config` passe par `TF_VAR_*` (audit sc1).
- **Ce que la CI détient déjà** : `SOPS_AGE_KEY` (`ansible.sops.yaml` seul), la clé SSH root (0028), le client OLM `ci_runner`, la passphrase **dédiée** du state de `pangolin_config` et des clés S3 en lecture seule pour en lire les sorties. Environnement `production` : `main` seulement.
- **Une PR ne lit aucun environnement** (limités à `main`) ; une PR de fork n'a aucun secret.
- **Un plan exécute le code de la PR** (`data "external"`, provider bumpé par Renovate) : avec des secrets, c'est de l'exécution de code avec secrets.
- **`pangolin_config`** : API Pangolin derrière `int-api-allowlist` (un runner GitHub est refusé : OLM + passerelle, ou runner sur le LAN) ; plan jamais vide à l'époque ; « No changes » aveugle sur les attributs optional+computed non déclarés.

## Décision

Proposée le 2026-11-12, **non retenue** : plan nocturne de dérive de `pangolin_config` seul (le module que l'UI fait dériver, 0006), sur `main`, environnement `tofu-drift`, avec ntfy au moindre écart nouveau, sans plan en commentaire ni en log.

**Pas d'apply en CI**, quelle que soit l'option :

- il demande la lecture-écriture partout (Pangolin, GitHub admin, Hetzner qui supprime les VM, S3), plus que la clé SSH de 0028 ;
- « appliquer le plan relu » suppose un humain (un `replace`, un `delete` ou un « No changes » trompeur exige un jugement) et l'environnement n'a pas de relecteur ;
- un plan enregistré n'est pas rejouable entre CI et local sans verrou commun ; les rotations par `-replace` et un `-target` sur un plan relu (budgets IA non appliqués) n'ont pas d'équivalent en CI simple.

## Alternatives écartées

- **(a) Plan de `pangolin_config` sur les PR** : une PR est du code non relu qui tournerait avec des jetons d'admin ; l'environnement limité à `main` ne la sert pas ; le plan en commentaire publie domaines, IP et noms ; un plan jamais vide fait du bruit à chaque PR.
- **(b) Plan de tous les modules** : pire, root cloud en CI, la clé age du fichier racine, 12 modules à refondre en `TF_VAR`, et un plan écrit le state.
- **(c) Plan nocturne sur `main`** : la recommandation, écrite jusqu'au bout (#1479) puis abandonnée, voir Conséquences.
- **(d) Statu quo** : la dérive ne se voit qu'au prochain plan manuel ; c'est ce qui reste, les jetons restant sur le poste de Sylvain et dans le shell de l'agent.

## Conséquences

Rejet du 2026-11-13. #1479 a été relue, CI verte, fermée sans fusion : pour planifier, le runner a besoin des seize variables du module, donc des jetons des providers, et les jetons en lecture seule n'existent pas partout :

- **Pangolin** : une clé d'API peut être limitée à la lecture, derrière la liste d'adresses de l'API.
- **Uptime Kuma** : un seul compte, tous droits ; ses clés d'API ne servent qu'à `/metrics` et aux pushs.
- **Pocket ID** : une clé d'API hérite des droits de son utilisateur ; celle d'un admin permet de créer un admin ou un client OIDC, donc de prendre toutes les applis en SSO.
- **Telegram, ntfy, Anthropic** : leurs jetons sont relus par les providers, une valeur factice donne un écart permanent.
- **Passphrase du state** : inévitable ; le state déchiffré contient déjà presque tous ces secrets.

Voie non retenue, gardée pour mémoire : le même plan lancé par un timer sur le LXC Newt (adresse déjà autorisée), sans rien chez GitHub.

Les plans restent à la main ou par un agent (`pangolin-config-plan`). [0024](0024-deploiement-au-merge.md) reste telle quelle.

## Liens

#704 ; [0006](0006-objets-faits-main-audites.md), [0018](0018-secrets-depot-prive.md), [0021](0021-provider-pangolin-du-fork.md), [0024](0024-deploiement-au-merge.md), [0028](0028-cle-ssh-de-ci-root.md), [0029](0029-fenetre-de-calme-du-deploiement.md) ; `.claude/skills/pangolin-config-plan/SKILL.md`, `tofu/pangolin_config/README.md`, `docs/conventions/{ci,opentofu,secrets}.md`.
