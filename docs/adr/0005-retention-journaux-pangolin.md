# 0005. Base de Pangolin : rétention des journaux bornée

> État au 2026-12-07 : la rétention est déclarée en Tofu (`pangolin_org` dans
> `tofu/pangolin_config/org.tf`), plus « hors code » : un Pangolin reconstruit
> la retrouve par le plan. Les requêtes sont à **7 jours** (et non 30 :
> commit `278cfdd2`, la base faisait 924 Mo le 12/11/2026 à 30 jours) ;
> connexions 30 jours, actions 90 jours, inchangés. Les accès sont passés de 90 à
> **30 jours** le 01/01/2027 (2,9 millions de lignes, la moitié de la base).
> Le `VACUUM` a été joué le 18/11/2026 (924 → 631 Mo, Pangolin arrêté 1 min 15), puis le
> 01/01/2027 après cette baisse (795 → 423 Mio, arrêté 24 s) : procédure dans
> [vacuum-base-pangolin.md](../runbooks/vacuum-base-pangolin.md), commit
> `19bed486`.

- **Statut** : acceptée (rétention) ; VACUUM joué le 18/11/2026 et le 01/01/2027
- **Date** : 2026-10-28

## Contexte

Pangolin garde ses journaux (requêtes, connexions, accès, actions) dans sa
base SQLite `db.sqlite`, sauvegardée chaque nuit. La rétention de l'org
valait 9001 jours, donc sans fin : la base ne faisait que grossir. Une base
plus grosse rallonge la copie de sauvegarde ; le 07/10/2026, une sauvegarde
avait déjà figé Pangolin sur un verrou SQLite
([0001](0001-sauvegardes-borgmatic.md)).

## Décision

- Rétention des journaux de l'org réglée par l'API de Pangolin : requêtes et
  connexions **30 jours**, accès et actions **90 jours**.
- Un `VACUUM` de `db.sqlite` pour rendre la place déjà prise : joué le
  18/11/2026, 924 → 631 Mo ([runbook](../runbooks/vacuum-base-pangolin.md),
  commit `19bed486`). La PR de cette décision n'en disait rien.

## Alternatives écartées

- **Garder la rétention par défaut** : croissance sans borne de la base et
  de chaque archive.

## Conséquences

- Les journaux d'accès au-delà de 30 jours (90 jusqu'au 01/01/2027) sont perdus
  (les archives Borg en gardent l'historique selon leur propre rétention).
- Réglage hors code : un Pangolin reconstruit depuis Borg le retrouve dans
  sa base, un Pangolin neuf non. À reporter à la main dans ce cas.

## Liens

PR #915 (section « hors code ») ; PR #715 (incident du verrou SQLite) ;
[runbooks/reconstruction-pangolin.md](../runbooks/reconstruction-pangolin.md).
