# karakeep

[Karakeep](https://karakeep.app/) sur **https://keep.sylvain.cloud** : favoris
et lecture différée. VM docker, `dc@karakeep`. Réglages et raisons dans
`defaults/main.yml` et `templates/compose.yaml`.

## Trois liens le dimanche soir

`karakeep-reread.timer` (dimanche 18:30) publie sur ntfy (topic `scripts`)
trois liens tirés au hasard parmi les 50 plus anciens non archivés, avec un
bouton chacun vers leur page Karakeep. Archiver un lien le sort du tirage ; un
lien ni lu ni archivé peut revenir. Le script ne fait que lire.

- Clé Karakeep : `homepage_karakeep_api_key`, la même que le widget de Homepage.
- Essai sans message : `sudo systemd-run --pipe --wait -p EnvironmentFile=/etc/karakeep-reread.env python3 -I /usr/local/libexec/karakeep_reread.py --public-url https://keep.sylvain.cloud --ntfy-url https://ntfy.sylvain.cloud --topic scripts --dry-run`
- Envoi tout de suite : `sudo systemctl start karakeep-reread` ; journal : `journalctl -u karakeep-reread`.
- Arrêter : `karakeep_reread_enabled: false` dans `host_vars/docker`, puis `docker.yml --tags karakeep` (retire le timer, le script et les clés).
