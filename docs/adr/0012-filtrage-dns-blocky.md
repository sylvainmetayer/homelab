# 0012. Filtrage DNS du réseau local : Blocky

- **Statut** : acceptée ; déployée sur le Pi et le LXC newt (#945 ; vue sur le LXC par #1121) ; bascule du DHCP de la Bbox **pas faite**, reportée et à réévaluer vers mars 2027 (voir « État au 08/12/2026 » ; aucun client sur les deux instances au 2026-11-05)
- **Date** : 2026-10-28
- **Constaté depuis** : décembre 2026, Blocky du Pi arrêté, le poste de Sylvain (seul réglé sur Blocky) n'a plus d'Internet du tout (constaté par Sylvain) : [dns-blocky.md](../runbooks/dns-blocky.md).

## Contexte

Le réseau local n'a aucun filtrage DNS (publicités, traqueurs ; confirmé par
Sylvain le 2026-10-28, ni NextDNS ni autre). Une piste « AdGuard Like » a été
ouverte puis fermée (« completed ») en janvier 2026, sans déploiement (#29,
seule mention : NextDNS). Tout le reste du homelab est déclaré dans le
dépôt et déployé par Ansible ; un DNS réglé dans une UI y ferait exception.

## Décision

**Blocky**, parce que sa configuration est un fichier YAML : un rôle Ansible
le template, Molecule le valide, une PR le relit, comme le reste du dépôt.

- **Deux instances**, que le DHCP de la Bbox devra annoncer toutes les deux une fois la bascule faite :
  le Pi (conteneur) et le LXC newt (binaire, pas de Docker).
- **Listes** HaGeZi Pro et TIF medium ; amont en DoT chez Quad9 et Mullvad
  (Quad9 remplacé par DNS4EU sans filtre le 2026-11-24 : il refuse toute
  requête venue de France, REFUSED EDE 18).
- **Bascule du DHCP** à faire à la main dans la Bbox
  ([runbook](../runbooks/dns-blocky.md)) : pas encore faite.

**État au 2026-11-11** : la bascule n'est pas faite. Un relevé de 4 jours (depuis le 01/11) n'a vu que l'hôte lui-même interroger chaque instance (`blocky-check`), bien que toutes deux répondent depuis le LAN ; il ne dit pas si la Bbox annonce Blocky sans que les baux aient été renouvelés ; les documents qui la disaient faite ont été corrigés.

**État au 08/12/2026** (confirmé par Sylvain) : Blocky n'est le DNS que du poste de Sylvain, réglé sur le poste, pas par le DHCP de la Bbox. Le reste de la maison utilise le DNS de la Bbox. Cela dure environ trois mois ; la bascule du DHCP pour toute la maison est à décider vers mars 2027. Le constat « Blocky arrêté, plus d'Internet du tout » vient de ce poste, pas de la maison entière.

## Alternatives écartées

- **AdGuard Home** et **Technitium DNS** : configurés surtout par leur UI ;
  leur état vit dans leur propre base ou fichier réécrit par l'appli, pas
  dans le dépôt.
- **NextDNS** (#29) : service tiers, hors de l'infrastructure as code
  (jamais mis en place).

## Conséquences

- Pas d'UI d'administration : un domaine à débloquer passe par une PR.
- Le DNS des appareils réglés sur Blocky en dépend (aujourd'hui le seul poste de Sylvain, toute la maison après la bascule) : deux hôtes, une panne de l'un ne
  devrait rien couper (constaté pourtant : Pi arrêté, poste sans Internet). Le DHCP se règle dans l'UI de la Bbox, hors du dépôt.
- Le LXC newt passe à 1 Gio (Blocky y prend jusqu'à 384 Mio avec ses listes).

## Liens

Issue #29 ; décision du 2026-10-28, hors PR.
