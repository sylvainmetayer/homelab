# Rôle `tbm_alerts`

Perturbations TBM des lignes suivies (bus 31, 35, 87, tram B), sur ntfy (topic `scripts`). Sur la VM docker (`docker.yml`, tag `tbm_alerts`), `tbm-alerts.timer` lance `files/tbm_alerts.py` toutes les 10 minutes de 7 h à 21 h, heure de Paris, tous les jours. Une perturbation publiée la nuit sonne à 7 h si elle court encore.

- **Source** : messages SIRI Lite de l'open data de Bordeaux Métropole, sans clé personnelle. Seul le canal « Perturbation » compte ; les messages « Information » (offres, enquêtes) sont ignorés.
- **Une fois par message**, puis de nouveau si TBM change son texte ou les lignes suivies qu'il touche. Tout ce qui est nouveau dans un passage tient dans une seule notification : le détail jusqu'à trois perturbations, les titres seuls au-delà. Le premier passage envoie donc la liste de ce qui est en cours.
- **Ajouter une ligne** : sa référence (`bordeaux:Line:<n>:LOC`, `lines-discovery.json` du même flux ; le numéro des trams n'est pas leur lettre, B = 60) dans `tbm_alerts_lines`.
- **Pannes** : flux illisible depuis plus de 24 h, ou ntfy injoignable, et l'unité échoue ; la règle `unit-failed` de `log_alerts` alerte. Pas de moniteur Uptime Kuma.
- **État** : `/var/lib/tbm-alerts/state.json`, non sauvegardé ; perdu, les perturbations en cours sonnent une fois de plus.

Vérifier : `sudo systemctl start tbm-alerts && journalctl -u tbm-alerts -n 5`.
