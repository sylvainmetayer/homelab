#!/usr/bin/env bash
# Ouvre la PR qui installe la dernière image de Popote : Renovate ne lit pas ce paquet privé.
# Ne fusionne ni n'installe rien. Demande gh, connecté.
set -euo pipefail
app=sylvainmetayer/popote depot=sylvainmetayer/homelab
fichier=ansible/roles/popote/templates/compose.yaml

passage=$(gh run list -R "$app" --workflow CI --branch main --event push --status success --limit 1 --json databaseId --jq '.[0].databaseId')
job=$(gh api "repos/$app/actions/runs/$passage/jobs" --jq '.jobs[] | select(.name == "image").id')
image=$(gh api --allow-escape-sequences "repos/$app/actions/jobs/$job/logs" | grep -oE 'popote:main@sha256:[0-9a-f]{64}' | tail -n 1) ||
  { echo "Aucune image lue dans le journal du passage $passage." >&2; exit 1; }

git fetch -q origin main
if grep -qF "$image" <<< "$(git show "origin/main:$fichier")"; then echo "Popote est à jour."; exit 0; fi
branche="chore/popote-${image: -12}"
url=$(gh pr list -R "$depot" --head "$branche" --json url --jq '.[0].url // ""')
if [ -n "$url" ]; then echo "$url"; exit 0; fi

# Un worktree jetable : le checkout où la commande est lancée n'est pas touché.
tmp=$(mktemp -d)
trap 'git worktree remove --force "$tmp/w" 2>/dev/null; rm -rf "$tmp"' EXIT
git worktree add -q --detach "$tmp/w" origin/main
cd "$tmp/w"
sed -i -E "s#popote:main@sha256:[0-9a-f]{64}#$image#" "$fichier"
[ "$(git diff --numstat)" = "$(printf '1\t1\t%s' "$fichier")" ] || { echo "Changement inattendu, rien n'est poussé." >&2; exit 1; }
git commit -q -m "chore(popote): nouvelle image" -- "$fichier"
# -f : une branche restée sans PR (« gh pr create » raté) ne bloque pas la suivante.
git push -qf origin "HEAD:refs/heads/$branche"
gh pr create -R "$depot" --head "$branche" --title "chore(popote): nouvelle image" \
  --body "Dernière image de \`$app\` (passage $passage). La fusion l'installe : copier les données avant, \`docs/mes-applis.md\`."
