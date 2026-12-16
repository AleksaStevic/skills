#!/usr/bin/env bash
# Usage: bash rebase.sh <plan.tsv>
# For each drop/rebase row, in plan order: save the old tip in refs/backup/rebase-<date>/<branch>,
# then move the branch onto origin/<base>. A conflict leaves that rebase stopped for resolution.
# Writes status.tsv next to the plan and prints it.
set -uo pipefail

PLAN=$1
OUT=$(dirname "$PLAN")
DATE=$(basename "$OUT")
STATUS="$OUT/status.tsv"
G="git -c core.hooksPath=/dev/null" # unquoted on use: bash splits it into words, zsh would not
export GIT_EDITOR=true

: >"$STATUS"
while IFS=$'\t' read -r path br action base how pr ahead behind note tip <&3; do
  case $action in drop | rebase) ;; *) continue ;; esac
  # Columns: path branch base action pr result old detail
  put() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$path" "$br" "$base" "$action" "$pr" "$1" "${old:--}" "$2" >>"$STATUS"; }
  old=
  cd "$path" || { put error "cannot enter the worktree"; continue; }
  gd=$(git rev-parse --absolute-git-dir)
  if [ "$(git symbolic-ref -q --short HEAD)" != "$br" ] || [ "$(git rev-parse HEAD)" != "$tip" ] ||
    [ -n "$(git status --porcelain --untracked-files=normal)" ] ||
    [ -d "$gd/rebase-merge" ] || [ -d "$gd/rebase-apply" ] || [ -f "$gd/MERGE_HEAD" ]; then
    put skip "changed since the plan"
    continue
  fi
  old=$(git rev-parse HEAD)
  ref="refs/backup/rebase-$DATE/$br"
  detail=
  if ! git update-ref "$ref" "$old" "" 2>/dev/null; then # "" = create only, never overwrite
    kept=$(git rev-parse -q --verify "$ref") || { put error "cannot create $ref"; continue; }
    [ "$kept" != "$old" ] && detail="$ref kept from an earlier run"
  fi

  if [ "$action" = drop ]; then
    msg=$($G rebase -q --no-update-refs --no-autostash --onto "origin/$base" HEAD 2>&1)
  else
    msg=$($G rebase -q --no-update-refs --no-autostash "origin/$base" 2>&1)
  fi
  rc=$?
  if [ -d "$gd/rebase-merge" ] || [ -d "$gd/rebase-apply" ]; then
    put conflict "$(git diff --name-only --diff-filter=U | paste -sd ' ' -)${detail:+ $detail}"
  elif [ $rc -ne 0 ]; then
    put error "$(printf '%s' "$msg" | head -1)"
  else
    put "done" "ahead=$(git rev-list --count "origin/$base..HEAD")${detail:+ $detail}"
  fi
done 3<"$PLAN"

echo "status: $STATUS"
{ printf 'path\tbranch\tbase\taction\tpr\tresult\told\tdetail\n'; cat "$STATUS"; } | column -t -s $'\t'
