#!/usr/bin/env bash
# Usage: bash push-commands.sh <status.tsv>    (plan.tsv must be in the same folder)
# Prints a force-push command for each branch with an open PR that this skill moved today (it has a
# refs/backup/rebase-<date>/<branch> ref) and that now differs from its remote, then the backup cleanup command.
# Pushes nothing. When the remote has commits that no local tip of the day has, it prints a warning instead.
set -uo pipefail

STATUS=$1
OUT=$(dirname "$STATUS")
DATE=$(basename "$OUT")

while IFS=$'\t' read -r path br action base how pr ahead behind note tip <&3; do
  case $pr in *OPEN) ;; *) continue ;; esac
  ref="refs/backup/rebase-$DATE/$br"
  git rev-parse -q --verify "$ref" >/dev/null || continue
  gd=$(git -C "$path" rev-parse --absolute-git-dir) || continue
  if [ -d "$gd/rebase-merge" ] || [ -d "$gd/rebase-apply" ]; then echo "# $br: rebase still in progress, no push"; continue; fi
  git -C "$path" merge-base --is-ancestor "origin/$base" HEAD || { echo "# $br: not on origin/$base (rebase aborted?), no push"; continue; }
  remote=$(git rev-parse -q --verify "refs/remotes/origin/$br") || { echo "# $br: origin/$br does not exist"; continue; }
  head=$(git -C "$path" rev-parse HEAD)
  [ "$head" = "$remote" ] && continue
  # The old tip of this run (status.tsv), or HEAD when this run did not move the branch.
  old=$(awk -F'\t' -v b="$br" '$2 == b { print $7 }' "$STATUS")
  case $old in "" | -) old=$head ;; esac
  n=$(git rev-list --count "$remote" "^$ref" "^$old") || { echo "# $br: cannot compare with origin/$br, no push"; continue; }
  if [ "$n" -gt 0 ]; then echo "# $br: origin/$br has $n commit(s) that the local tips lack, no push"; continue; fi
  echo "git push --force-with-lease=$br:$remote origin $br"
done 3<"$OUT/plan.tsv"

echo "# Backup refs stay. To delete them later:"
echo "git for-each-ref --format='%(refname)' refs/backup/rebase-$DATE | xargs -n1 git update-ref -d"
