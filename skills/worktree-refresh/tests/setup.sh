#!/usr/bin/env bash
set -euo pipefail
# Builds a sandbox for tests/run.sh: bare origin $T/origin.git, main worktree $T/repo (develop), linked worktrees $T.<branch>,
# and PR fixtures in $T/fx for the fake gh. macOS (BSD sed).
T=${WTR_T:-/tmp/wtr-test}
rm -rf "$T" "$T".* ; mkdir -p "$T/fx"
export GIT_AUTHOR_NAME=Me GIT_COMMITTER_NAME=Me GIT_AUTHOR_EMAIL=me@x.io GIT_COMMITTER_EMAIL=me@x.io
git init -q --bare -b develop "$T/origin.git"
git init -q -b develop "$T/repo"; cd "$T/repo"
git config user.email me@x.io; git config user.name Me
git remote add origin "$T/origin.git"
c() { git add -A; git commit -qm "$1"; }
seq 1 10 > a.txt; echo b > b.txt; echo c > c.txt; printf '*.local.json\n.scratch/\n' > .gitignore; c init
git push -q -u origin develop; git remote set-head origin develop
git switch -q -c release/x; echo r > r.txt; c R; git push -q origin release/x
git switch -q -c feat-merged develop; echo b-feat > b.txt; c "F1 change b"; git push -q origin feat-merged; FM=$(git rev-parse HEAD)
git switch -q -c feat-merged-extra develop; echo c-feat > c.txt; c "F2 change c"; git push -q origin feat-merged-extra; FX=$(git rev-parse HEAD); echo e > e.txt; c "F2 extra"
git switch -q -c feat-parent develop; echo p > p.txt; c P; git push -q origin feat-parent
git switch -q -c feat-child feat-parent; echo ch > ch.txt; c C; FC=$(git rev-parse HEAD); git push -q origin feat-child
git switch -q feat-parent; git merge -q --no-ff feat-child -m "Merge child"; git push -q origin feat-parent; FP=$(git rev-parse HEAD)
git switch -q -c feat-open develop; echo f > f.txt; c "open work"; git push -q origin feat-open
git switch -q -c feat-conflict-a develop; sed -i '' 's/^5$/5-a/' a.txt; c "A edits line 5"; git push -q origin feat-conflict-a
git switch -q -c feat-conflict-b develop; sed -i '' 's/^6$/6-b/' a.txt; echo bb > bfile.txt; c "B edits line 6, adds bfile"; git push -q origin feat-conflict-b
git switch -q -c feat-other develop; echo o > o.txt; c "other work"; git push -q origin feat-other
git switch -q -c feat-dirty develop; echo d > d.txt; c "dirty work"
git switch -q -c feat-locked develop; echo l > l.txt; c "locked work"
git switch -q -c feat-rebasing develop; sed -i '' 's/^7$/7-r/' a.txt; c "R edits line 7"
git switch -q -c feat-nopr-rel release/x; echo n > n.txt; c N
git switch -q -c feat-nopr-other develop; echo q > q.txt; GIT_AUTHOR_EMAIL=other@x.io c "Q by other"
git switch -q develop
echo b-feat-evolved > b.txt; c "F1 change b (#1)"; M1=$(git rev-parse HEAD)
echo c-feat > c.txt; c "F2 change c (#2)"; M2=$(git rev-parse HEAD)
echo p > p.txt; echo ch > ch.txt; c "P and C (#5)"; M5=$(git rev-parse HEAD)
sed -i '' -e 's/^5$/5-dev/' -e 's/^6$/6-dev/' -e 's/^7$/7-dev/' a.txt; c "dev edits lines 5-7"
git push -q origin develop
git switch -q release/x; echo r2 >> r.txt; c R2; git push -q origin release/x; git switch -q develop
git push -q origin --delete feat-parent
git branch feat-uptodate develop; git push -q origin feat-uptodate
# release/y: merged into develop, then got feat-late merged into it -> live again
git switch -q -c release/y develop; echo y > y.txt; c Y; git push -q origin release/y; RY=$(git rev-parse HEAD)
git switch -q develop; git merge -q --no-ff release/y -m "Merge release/y (#11)"; M11=$(git rev-parse HEAD); git push -q origin develop
git switch -q -c feat-late release/y; echo late > late.txt; c LATE; git push -q origin feat-late; FL=$(git rev-parse HEAD)
git switch -q release/y; git merge -q --no-ff feat-late -m "Merge feat-late (#12)"; M12=$(git rev-parse HEAD); git push -q origin release/y
# release/z: got feat-relok merged, then was merged into develop and did not move
git switch -q -c release/z develop; echo z > z.txt; c Z; git push -q origin release/z
git switch -q -c feat-relok release/z; echo ok > ok.txt; c OK; git push -q origin feat-relok; FO=$(git rev-parse HEAD)
git switch -q release/z; git merge -q --no-ff feat-relok -m "Merge feat-relok (#14)"; git push -q origin release/z; RZ=$(git rev-parse HEAD)
git switch -q develop; git merge -q --no-ff release/z -m "Merge release/z (#13)"; M13=$(git rev-parse HEAD); git push -q origin develop
git branch feat-uptodate2 develop
git switch -q -c feat-p2 develop; echo p2 > p2.txt; c P2; git push -q origin feat-p2; P2=$(git rev-parse HEAD)
git switch -q -c feat-c2 feat-p2; echo c2 > c2.txt; c C2; git push -q origin feat-c2; C2=$(git rev-parse HEAD)
git switch -q develop; git merge -q --no-ff feat-p2 -m "Merge feat-p2 (#20)"; M20=$(git rev-parse HEAD); git push -q origin develop
git switch -q feat-p2; git merge -q --no-ff feat-c2 -m "Merge feat-c2 (#21)"; M21=$(git rev-parse HEAD); git push -q origin feat-p2; git switch -q develop
git push -q origin --delete feat-p2
for b in feat-merged feat-merged-extra feat-child feat-open feat-conflict-a feat-conflict-b feat-other feat-dirty feat-locked feat-rebasing feat-nopr-rel feat-nopr-other feat-uptodate feat-late feat-relok feat-c2; do git worktree add -q "$T.$b" "$b"; done
git worktree add -q --detach "$T.detached" develop
git worktree lock "$T.feat-locked"
touch "$T.feat-dirty/untracked.txt"
( cd "$T.feat-rebasing" && git rebase -q origin/develop >/dev/null 2>&1 || true )
mkdir -p "$T.feat-merged/.scratch/sub"; echo 1 > "$T.feat-merged/.scratch/n1.md"; echo 2 > "$T.feat-merged/.scratch/sub/n2.md"
echo '{}' > "$T.feat-merged/cfg.local.json"
pr() { m=null; [ -n "${7:-}" ] && m="\"2026-11-20T10:$7:00Z\""; printf '[{"number":%s,"state":"%s","author":{"login":"%s"},"baseRefName":"%s","headRefOid":"%s","mergedAt":%s}]\n' "$2" "$3" "$4" "$5" "$6" "$m" > "$T/fx/$1.json"; }
pr feat-merged 1 MERGED me-login develop "$FM" 00
pr feat-merged-extra 2 MERGED me-login develop "$FX" 00
pr feat-child 4 MERGED me-login feat-parent "$FC" 01
pr feat-parent 5 MERGED me-login develop "$FP" 02
pr feat-open 6 OPEN me-login develop "$(git rev-parse feat-open)"
pr feat-conflict-a 7 OPEN me-login develop "$(git rev-parse feat-conflict-a)"
pr feat-conflict-b 8 OPEN me-login develop "$(git rev-parse feat-conflict-b)"
pr feat-other 9 OPEN someone-else develop "$(git rev-parse feat-other)"
pr feat-uptodate 10 OPEN me-login develop "$(git rev-parse feat-uptodate)"
pr release_y 11 MERGED me-login develop "$RY" 03
pr feat-late 12 MERGED me-login release/y "$FL" 04
pr release_z 13 MERGED me-login develop "$RZ" 06
pr feat-relok 14 MERGED me-login release/z "$FO" 05
pr feat-p2 20 MERGED me-login develop "$P2" 07
pr feat-c2 21 MERGED me-login feat-p2 "$C2" 08
git worktree add -q --detach "$T.detlocked" develop; git worktree lock "$T.detlocked"
echo setup ok
