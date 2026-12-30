# Effacé par erreur, appli par appli

Durées relevées le 30/12/2026 dans les applis en service. Presque tout attend
dans une corbeille : y regarder d'abord, sans rien effacer d'autre.

| Quoi | Où regarder | Gardé combien de temps |
|---|---|---|
| Une photo | `https://photos.sylvain.cloud`, **Corbeille** : [photo-effacee.md](photo-effacee.md) | 30 jours |
| Un fichier de kDrive | corbeille de kDrive, sur le site ; sinon la copie du NAS : [kdrive-nas.md](kdrive-nas.md) | le NAS n'efface jamais rien |
| Un document de Papra | `https://papra.sylvain.cloud`, **Documents supprimés** | 90 jours |
| Une dépense d'Ardoise | le groupe, **Réglages**, puis **Corbeille** : Restaurer | jusqu'à ce que quelqu'un la vide |
| Un contact, un rappel de Monica | la corbeille du coffre | 30 jours |
| Un rendez-vous, une tâche, un agenda entier (Nextcloud) | Agenda, sur le site, en bas à gauche : **Corbeille** | 30 jours |
| Un fichier de Nextcloud | Fichiers, **Fichiers supprimés** | 30 jours, moins si la place manque |
| Une page du wiki | Réglages, **Maintenance**, **Corbeille** (compte administrateur) | 30 jours |
| Une note d'Obsidian | la corbeille du PC, si elle a été effacée depuis le PC | jusqu'à ce qu'on la vide |
| Un repas ou une recette de Popote | le bouton **Annuler**, juste après | rien ensuite : sauvegarde |
| Un contact du téléphone (Nextcloud) | **pas de corbeille** | sauvegarde |
| Un lien de Karakeep, un voyage de TREK | **pas de corbeille** | sauvegarde |
| Un film ou une série | [restaurer-films-froids.md](restaurer-films-froids.md) | copie chez OVH, environ deux jours pour récupérer |

## Rien dans la corbeille

Chaque appli est sauvegardée la nuit (Borg) : 7 archives quotidiennes, 4
hebdomadaires, 6 mensuelles. Ce qui a été créé puis effacé dans la même journée
n'y est pas.

1. **Noter l'heure de l'effacement** : l'archive à lire est celle de la nuit
   d'avant, et elle disparaît au bout de quelques jours.
2. **Ne pas restaurer toute l'appli** pour une seule chose : tout ce qui a été
   saisi depuis serait perdu.
3. Sortir la sauvegarde **à côté**, sans toucher à l'appli, y lire ce qui manque
   et le ressaisir :
   [sauvegarde-et-restauration.md](sauvegarde-et-restauration.md#restauration-dessai-sans-toucher-a-lappli).

## Éviter la suite

Une synchronisation recopie aussi les effacements (Obsidian, contacts, kDrive).
Si beaucoup de choses viennent de disparaître d'un coup, couper le réseau du
téléphone ou du PC **avant** de chercher.
