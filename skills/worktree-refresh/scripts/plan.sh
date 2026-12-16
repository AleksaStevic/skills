#!/usr/bin/env bash
# Usage: bash plan.sh    (from any worktree of the repository)
# Fetches origin, then gives each worktree one action: skip, none, drop or rebase.
# Writes <git common dir>/worktree-refresh/<date>/plan.tsv and prints it.
# Changes nothing but remote-tracking refs (the fetch).
set -uo pipefail

DATE=$(date +%F)
COMMON=$(git rev-parse --path-format=absolute --git-common-dir) || exit 1
OUT="$COMMON/worktree-refresh/$DATE"
mkdir -p "$OUT"
PLAN="$OUT/plan.tsv"

git fetch --prune --quiet origin || { echo "plan.sh: git fetch failed" >&2; exit 1; }
DEF=$(wt config state default-branch) || { echo "plan.sh: no wt default branch" >&2; exit 1; }
ME=$(gh api user --jq .login 2>/dev/null) || { echo "plan.sh: gh api user failed (gh auth login?)" >&2; exit 1; }
EMAIL=$(git config user.email)
CUR=$(git rev-parse --show-toplevel)

has_remote() { git show-ref -q --verify "refs/remotes/origin/$1"; }
plus() { git cherry "$1" "$2" | grep -c '^+'; }

# pr <branch> -> "number<TAB>state<TAB>author<TAB>base<TAB>headOid<TAB>mergedAt": the open PR, else the newest merged, else the newest closed.
pr() {
  gh pr list --head "$1" --state all --limit 50 --json number,state,author,baseRefName,headRefOid,mergedAt \
    --jq 'first(.[] | select(.state == "OPEN")) // first(.[] | select(.state == "MERGED")) // first(.[]) // empty
          | [.number, .state, .author.login, .baseRefName, .headRefOid, (.mergedAt // "-")] | @tsv' 2>/dev/null </dev/null
}

# merged_pr <branch> -> "number<TAB>base<TAB>headOid<TAB>mergedAt" of the branch's own merged PR (one into the default branch first), or nothing.
merged_pr() {
  gh pr list --head "$1" --state merged --limit 50 --json number,baseRefName,headRefOid,mergedAt \
    --jq "first(.[] | select(.baseRefName == \"$DEF\")) // first(.[]) // empty | [.number, .baseRefName, .headRefOid, .mergedAt] | @tsv" 2>/dev/null </dev/null
}

# have <pr number> <oid> -> true when the PR head commit is in the local repository (fetched from refs/pull/<n>/head when missing).
have() {
  git cat-file -e "$2^{commit}" 2>/dev/null || git fetch -q origin "refs/pull/$1/head" 2>/dev/null
  git cat-file -e "$2^{commit}" 2>/dev/null
}

# climb <branch> [<mergedAt>] -> the first live branch up the chain of merged PRs. The top of the chain is the default branch.
# The climb passes a merged branch only when the work one level down reached it before its own merge: that PR merged
# earlier (<mergedAt>, ISO 8601 UTC, so a string compare works), or, without a PR below, the origin tip of the branch is in
# the head of its merged PR. History rewritten later (a rebased release branch) does not change either test.
climb() {
  local b=$1 after=${2:--} out n next oid at i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    [ "$b" = "$DEF" ] && break
    out=$(merged_pr "$b") || return 1
    [ -z "$out" ] && break
    IFS=$'\t' read -r n next oid at <<<"$out"
    if [ "$after" != - ]; then
      [ "$after" \< "$at" ] || break
    elif has_remote "$b"; then
      { have "$n" "$oid" && git merge-base --is-ancestor "origin/$b" "$oid"; } || break
    fi
    b=$next
    after=$at
  done
  echo "$b"
}

# cherry_base <branch> -> the candidate with the fewest branch commits missing from it; a tie goes to the default branch.
# Candidates: the default branch and the origin/release/* branches not merged into it
# (a merged release branch can only tie with the default branch).
cherry_base() {
  local br=$1 best=$DEF bestn c n
  bestn=$(plus "origin/$DEF" "$br")
  while [ "$bestn" -gt 0 ] && read -r c; do
    n=$(plus "origin/$c" "$br")
    if [ "$n" -lt "$bestn" ]; then best=$c; bestn=$n; fi
  done < <(git for-each-ref --format='%(refname:lstrip=3)' --no-merged "origin/$DEF" refs/remotes/origin/release)
  echo "$best"
}

# Columns: path branch action base how pr ahead behind note tip
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$path" "${br:--}" "$@"; }
skip() { row skip - - - - - "$1" -; }

classify() {
  local gd info num state author prbase oid mergedat base how others mode mb cherry ahead behind prcol=- note=-
  [ "$br" = - ] && br=
  case $flags in
    *bare*) skip "bare repository"; return ;;
    *prunable*) skip "directory missing"; return ;;
    *locked*) skip "locked"; return ;;
  esac
  gd=$(git -C "$path" rev-parse --absolute-git-dir)
  if [ -d "$gd/rebase-merge" ] || [ -d "$gd/rebase-apply" ]; then
    [ -z "$br" ] && br=$(sed 's|^refs/heads/||' "$gd"/rebase-*/head-name 2>/dev/null)
    skip "rebase in progress"; return
  fi
  if [ -f "$gd/MERGE_HEAD" ] || [ -f "$gd/CHERRY_PICK_HEAD" ] || [ -f "$gd/REVERT_HEAD" ]; then skip "merge in progress"; return; fi
  [ -z "$br" ] && { skip "no branch (detached HEAD)"; return; }
  if [ "$br" = "$DEF" ] || [ "$br" = master ]; then skip "default branch"; return; fi
  [ -n "$(git -C "$path" status --porcelain --untracked-files=normal)" ] && { skip "uncommitted changes"; return; }

  info=$(pr "$br") || { skip "gh pr list failed"; return; }
  IFS=$'\t' read -r num state author prbase oid mergedat <<<"$info"
  if [ -n "$num" ]; then
    [ "$author" != "$ME" ] && { skip "PR #$num is by $author"; return; }
    if [ "$state" = OPEN ]; then base=$prbase; how=pr
    else
      base=$(climb "$prbase" "$mergedat") || { skip "gh pr list failed"; return; }
      how=pr; [ "$base" != "$prbase" ] && how=pr-chain
    fi
    prcol="#$num $state"
  else
    base=$(climb "$(cherry_base "$br")") || { skip "gh pr list failed"; return; }
    how=cherry
    others=$(git log --no-merges --format=%ae "origin/$base..$br" 2>/dev/null | grep -vixF "$EMAIL" | sort -u | paste -sd ' ' -)
    [ -n "$others" ] && { skip "commits by $others"; return; }
  fi
  has_remote "$base" || { skip "origin/$base does not exist"; return; }

  mode=rebase
  if [ "$state" = MERGED ]; then
    # Proof: each branch commit after the fork from the base is in the PR head (git cherry's 3rd argument is that limit).
    if have "$num" "$oid" && mb=$(git merge-base "$br" "origin/$base") &&
      cherry=$(git cherry "$oid" "$br" "$mb") && ! grep -q '^+' <<<"$cherry"; then mode=drop
    else note="merged PR, but local commits outside its head"
    fi
  fi
  if [ "$mode" = drop ] && [ "$(git rev-parse "$br")" = "$(git rev-parse "origin/$base")" ]; then mode=none; note="equal to origin/$base"
  elif [ "$mode" = rebase ] && git merge-base --is-ancestor "origin/$base" "$br"; then mode=none; note="up to date$([ "$note" != - ] && echo ", $note")"
  fi
  ahead=$(git rev-list --count "origin/$base..$br")
  behind=$(git rev-list --count "$br..origin/$base")
  row "$mode" "$base" "$how" "$prcol" "$ahead" "$behind" "$note" "$(git rev-parse "$br")"
}

: >"$PLAN"
last=
while IFS=$'\t' read -r path br flags <&3; do
  line=$(classify)
  if [ "$path" = "$CUR" ]; then last=$line; else printf '%s\n' "$line" >>"$PLAN"; fi
done 3< <(git worktree list --porcelain | awk '
  function out() { if (p != "") print p "\t" b "\t" f; p = "" }
  /^worktree / { out(); p = substr($0, 10); b = "-"; f = "-" }
  /^branch /   { b = substr($0, 8); sub(/^refs\/heads\//, "", b) }
  /^(bare|locked|prunable)/ { f = f " " $1 }
  END { out() }')
[ -n "$last" ] && printf '%s\n' "$last" >>"$PLAN"

echo "plan: $PLAN   default branch: $DEF   you: $ME <$EMAIL>"
{ printf 'path\tbranch\taction\tbase\thow\tpr\tahead\tbehind\tnote\n'; cut -f1-9 "$PLAN"; } | column -t -s $'\t'
