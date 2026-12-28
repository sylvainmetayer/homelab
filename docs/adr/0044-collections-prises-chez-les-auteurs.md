# 0044. Collections et rôles Ansible pris chez leurs auteurs, figés par commit

- **Statut** : acceptée
- **Date** : 2026-12-28

## Contexte

Ansible Galaxy a été compromis le 07/12/2026 et découvert le 26/12 ; le site est fermé depuis, sans liste des collections touchées. Trois déploiements y avaient téléchargé des collections entre-temps : deux des trois copies ont été comparées au code des auteurs et sont identiques, la troisième (08/12) n'existe plus. Une version figée ne protégeait pas : c'est Galaxy qui dit ce que contient « 14.1.0 ». Et Galaxy fermé bloquait toute installation neuve.

## Décision

- `ansible/requirements.yml` désigne le dépôt GitHub de chaque auteur (`type: git`, `scm: git`) et l'**empreinte du commit** ; la version reste en commentaire, pour Renovate.
- Chaque installation passe `--no-deps` : une dépendance oubliée fait échouer le playbook au lieu de venir de Galaxy.
- `amazon.aws`, que rien n'utilisait, est retirée.
- Le délai de 3 jours de Renovate et la relecture à la main restent : aucune de ces mises à jour ne se fusionne seule.

## Alternatives écartées

- **Vérifier les signatures de Galaxy** : la plupart de ces collections n'en ont pas, et la clé vient du même endroit.
- **Copier les collections dans le dépôt** : des milliers de fichiers à relire à chaque montée, pour la même garantie que l'empreinte.
- **Attendre la réouverture** : rien ne garantit qu'elle dise quelles versions étaient touchées.

## Conséquences

- Bon : personne ne peut changer ce qu'une empreinte désigne, et une panne de Galaxy ne bloque plus rien.
- Mauvais : l'installation clone des dépôts entiers, plus lente à cache froid.
- Limite : le dépôt d'un auteur peut être piraté lui aussi ; le délai de 3 jours et la relecture sont la seule défense.
- Limite : le paquet Python `ansible` embarque des collections construites depuis Galaxy. Celui de `uv.lock` date d'avant le 07/12 ; ne le monter qu'une fois le bilan de l'incident publié.

## Liens

- `ansible/requirements.yml`, `renovate.json` (gestionnaire regex), [conventions Ansible](../conventions/ansible.md).
