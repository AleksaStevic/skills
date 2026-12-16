# Finish a stopped rebase

A rebase is in progress in one worktree and stopped on conflicts. Finish it there.

You have: the worktree path, the branch, the base (`origin/<base>`), and the old tip (the commit of the branch before this rebase; the same commit is in a backup ref).

## Hard rules

- Run every command inside the worktree: `git -C <path> ...`, or `cd <path> && ...` in the same command. The shell does not stay in the worktree between commands, and from another worktree `HEAD` is a different branch.
- Continue with `GIT_EDITOR=true git -c core.hooksPath=/dev/null rebase --continue`. Hooks stay off: they reformat files and need the project toolchain.
- Read the base only as `origin/<base>`.
- Change only what the conflict needs. No refactor, no unrelated fix.
- Verify with git only. Package managers stay off (no install, build, test, typecheck): several resolvers can run in parallel, and RAM is limited.
- Never push, fetch, `stash`, `reset --hard`, `clean`, or `checkout`/`restore` over the branch's work.

## Per stopped commit

1. Read the intent of the commit: `git show REBASE_HEAD`. Read what the base did to the same code since the fork: `git log --oneline <old tip>..origin/<base> -- <file>`, then `git show` of those commits. Look for the same change under another commit: `git log <old tip>..origin/<base> --grep=<ticket or subject>`, `git log -S<string> <old tip>..origin/<base>`.
2. The change is already in the base, in the same or an evolved form: take the base side for those hunks. When the commit becomes empty, `git rebase --skip`.
3. The change is genuine branch work: keep it, adapted to the current code of the base (moved files, renamed symbols), with the intent of both sides. Every branch change survives or has proof that the base has it. Every base change survives.
4. A version-only conflict in the `package.json` of a published types package: take the base version. Exception: the branch bumped to its own unpublished beta; keep that and report it. A lockfile: take the base version. When the dependencies of the branch then differ from the base, report "lockfile needs install".
5. Test files: combine both sides. Change an expectation only as far as the merge needs.
6. When you cannot tell the right resolution, choose the option that loses nothing (keep both sides, visibly), and report it as a concern.

When the rebase cannot be finished, run `git rebase --abort` (the branch returns to its old tip) and report why.

## Before you report

- No rebase in progress.
- No conflict markers: `git diff --name-only origin/<base> | xargs git grep -nE '^(<<<<<<<|=======|>>>>>>>)( |$)' --`.
- `git diff --check origin/<base>` is clean.
- Intent compare: `git range-diff origin/<base> <old tip> HEAD`, and `git diff origin/<base>...<old tip>` against `git diff origin/<base> HEAD`. Each branch change is present now, or has proof that the base has it.

Report: each resolution (file, commit, decision, reason), each skipped commit with its proof, the commits now ahead of the base, the concerns, and what you ran to verify.
