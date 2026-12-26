#!/bin/sh
# Un envoi de la copie froide (rôle media_cold) : le conteneur rclone, puis le
# résultat poussé au moniteur « Films et séries vers OVH ». L'URL push (jeton
# du moniteur) vient de l'environnement de l'unité (EnvironmentFile 0600) et
# passe à uptime-push par l'entrée standard, jamais par la ligne de commande.
# Usage : media-cold-run.sh <uptime-push> <compose.yaml>
set -u
push=$1 compose=$2
log=$(mktemp)
trap 'rm -f "$log"' EXIT

/usr/bin/docker compose --file "$compose" run --rm --no-TTY --quiet-pull rclone >"$log" 2>&1
rc=$?
cat "$log"

if [ "$rc" -eq 0 ]; then
	status=up msg="envoi terminé"
else
	# La dernière ligne d'erreur de rclone (par exemple « immutable file modified »).
	err=$(grep -E 'ERROR|Failed' "$log" | tail -n 1 | cut -c1-200)
	status=down msg="rclone code $rc : ${err:-voir journalctl -u media-cold}"
fi
echo "$status: $msg"

[ -n "${MEDIA_COLD_PUSH_URL:-}" ] || { echo "MEDIA_COLD_PUSH_URL vide : rien n'est poussé." >&2; exit "$rc"; }
printf 'url = "%s"\n' "$MEDIA_COLD_PUSH_URL" | "$push" --strict --agent media-cold - "$status" "$msg" || exit 2
exit "$rc"
