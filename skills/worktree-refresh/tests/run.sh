#!/usr/bin/env bash
# Sandbox check of the scripts: bash tests/run.sh   (macOS; needs wt and jq; builds $WTR_T, default /tmp/wtr-test)
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
S="$HERE/../scripts"
export WTR_T=${WTR_T:-/tmp/wtr-test} PATH="$HERE:$PATH"
bash "$HERE/setup.sh" >/dev/null || exit 1
cd "$WTR_T.feat-open" || exit 1

fail=0
check() { [ "$2" = "$3" ] || { echo "FAIL $1: got '$2', want '$3'"; fail=1; }; }
col() { awk -F'\t' -v b="$1" -v c="$2" '$2 == b { print $c }' "$3"; }

bash "$S/plan.sh" >/dev/null || exit 1
P=$(git rev-parse --path-format=absolute --git-common-dir)/worktree-refresh/$(date +%F)
for x in feat-child:drop:develop feat-merged:drop:develop feat-relok:drop:develop feat-late:drop:release/y \
  feat-merged-extra:rebase:develop feat-nopr-rel:rebase:release/x feat-open:rebase:develop feat-c2:skip:- \
  feat-other:skip:- feat-dirty:skip:- feat-locked:skip:- feat-nopr-other:skip:- feat-rebasing:skip:-; do
  IFS=: read -r b action base <<<"$x"
  check "$b action" "$(col "$b" 3 "$P/plan.tsv")" "$action"
  check "$b base" "$(col "$b" 4 "$P/plan.tsv")" "$base"
done
check "session worktree last" "$(tail -1 "$P/plan.tsv" | cut -f2)" feat-open

bash "$S/rebase.sh" "$P/plan.tsv" >/dev/null
check "drop equals base" "$(git rev-parse feat-merged)" "$(git rev-parse origin/develop)"
check "conflict stops" "$(col feat-conflict-a 6 "$P/status.tsv")" conflict
check "backup ref" "$(git rev-parse "refs/backup/rebase-$(date +%F)/feat-open")" "$(col feat-open 7 "$P/status.tsv")"
check "push commands" "$(bash "$S/push-commands.sh" "$P/status.tsv" | grep -c '^git push')" 2
out=$(bash "$S/prune-prep.sh" --min-age=0s) # not piped into grep -q: SIGPIPE would fail the pipe under pipefail
grep -q '.scratch archived: 2 files' <<<"$out" || { echo "FAIL .scratch archive"; fail=1; }

[ $fail = 0 ] && echo "all checks passed"
exit $fail
