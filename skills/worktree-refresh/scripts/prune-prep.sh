#!/usr/bin/env bash
# Usage: bash prune-prep.sh [extra wt step prune options]    (from any worktree of the repository)
# Lists the `wt step prune` candidates, copies each candidate's .scratch/ folder to
# <parent of the main worktree>/scratch-archive/<date>/<branch, / -> _>/ and checks the copy, and lists the other
# gitignored files of each candidate that are not build output and not copies from the main worktree.
# Removes nothing.
set -uo pipefail

DATE=$(date +%F)
COMMON=$(git rev-parse --path-format=absolute --git-common-dir) || exit 1
OUT="$COMMON/worktree-refresh/$DATE"
mkdir -p "$OUT"
MAIN=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
ARCHIVE="$(dirname "$MAIN")/scratch-archive/$DATE"
NOISE='(^|/)(node_modules|dist|build|out|coverage|\.angular|\.next|\.nuxt|\.turbo|\.cache|\.pixi|\.nx|\.scratch)/$|(^|/)\.husky/_/$|\.tsbuildinfo$|(^|/)\.DS_Store$'

wt step prune --dry-run --format=json "$@" >"$OUT/prune.json" || exit 1
echo "candidates: $OUT/prune.json"

jq -r '.[] | [.kind, (.branch // "-"), (.path // "-"), .reason, .target] | @tsv' "$OUT/prune.json" |
  while IFS=$'\t' read -r kind br path reason target; do
    echo "== ${br} ($kind, $reason $target) $path"
    [ "$path" = - ] && continue
    if [ -d "$path/.scratch" ]; then
      name=${br//\//_}
      [ "$br" = - ] && name=$(basename "$path")
      dest="$ARCHIVE/$name"
      # -n: an existing archive (an earlier run, another repository with the same branch) is never overwritten.
      mkdir -p "$dest" && cp -Rpn "$path/.scratch/." "$dest/" 2>/dev/null
      n=$(find "$path/.scratch" -type f | wc -l | tr -d ' ')
      d=$(diff -rq "$path/.scratch" "$dest" 2>&1) # diff exits 1 on a difference: keep it out of the pipe (pipefail)
      if printf '%s' "$d" | grep -vqF "Only in $dest"; then
        echo "   .scratch ARCHIVE INCOMPLETE: $dest differs from $path/.scratch"
      else echo "   .scratch archived: $n files -> $dest"
      fi
    fi
    git -C "$path" ls-files --others --ignored --exclude-standard --directory --no-empty-directory |
      grep -Ev "$NOISE" |
      while read -r f; do
        cmp -s "$path/$f" "$MAIN/$f" 2>/dev/null || echo "   ignored: $f"
      done
  done
