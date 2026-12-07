# 0022. Conteneurs : `no-new-privileges` par défaut, contrôlé en CI, `cap_drop` au cas par cas

> État au 2026-12-07 : `EXCEPTIONS` de `check_container_hardening.py` ne garde
> que `monica_v4` (gelée jusqu'à fin mars 2027) et `pangolin` (chemin d'accès à
> tout le reste), contre 27 services le 2026-11-03. `flip_planning` a
> `no-new-privileges` depuis le 2026-11-10 ; Paperless, cité dans les
> Conséquences, a été retiré le 2026-11-07
> ([container-hardening.md](../conventions/container-hardening.md)).

- **Statut** : acceptée
- **Date** : 2026-11-03

## Contexte

Certains services portaient déjà ces options, sans règle écrite. Molecule ne
démarre aucune image : une option perdue ne se voit pas, un conteneur cassé par
une option ne se voit qu'en prod. Motif du chantier
(confirmé par Sylvain le 2026-11-11) : la suite d'un audit de sécurité, une règle
unique là où les options variaient d'un service à l'autre, et une défense en
profondeur contre une image compromise.

## Décision

- **`no-new-privileges` sur tout service**, sauf exception listée avec sa raison.
  `check_container_hardening.py` (Lint) échoue sur un service sans l'option et
  sur une exception périmée. 27 services en exception au 2026-11-03.
- **`cap_drop: [ALL]`** quand l'image tourne sans privilège dès sa première
  instruction ; une image lancée en root ne l'a qu'avec un `cap_add` testé.
  Rien ne le contrôle en CI.
- `read_only` et réseau : au choix de chaque rôle (raison non écrite).

## Alternatives écartées

- **`cap_drop: [ALL]` partout** : les bases passent le dossier de données à un
  autre utilisateur, une capacité manquante se voit au redémarrage, sur les
  données ; les capacités des images s6 changent avec leurs scripts d'init.
- **Doctrine sans contrôle** : un oubli passerait inaperçu.

## Conséquences

- Immich et Newt ont `no-new-privileges` depuis le 2026-11-05 (Newt, Valkey,
  Swipe et Timelapse inspectées ; Dockerfiles et entrypoints amont lus pour le
  serveur, le ML et Postgres, images non lancées ; `cap_drop` toujours à faire) ; Pangolin, `flip_planning`, Paperless
  et Monica restent hors périmètre **sans analyse de l'image**, à faire avant
  de lever l'exception ; `borgmatic` du NAS : pas essayé.
- Non éprouvé au 2026-11-03 : file Sidekiq, crawl de Karakeep, mise à niveau
  automatique de MariaDB (QG homelab).
- Image automergée qui casse son `cap_add` : revert **et** retrait de la liste
  ([0008](0008-renovate-hebdomadaire.md)).

## Liens

PR #1132 à #1137, #1142 à #1144 ; [container-hardening.md](../conventions/container-hardening.md).
