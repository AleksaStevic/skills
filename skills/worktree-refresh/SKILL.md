---
name: worktree-refresh
description: "Rebase your own worktrees onto their base branches, then prune the merged ones."
disable-model-invocation: true
argument-hint: "[rebase,prune]"
---

Arguments: `$ARGUMENTS`

One pass over all worktrees of the current repository: bring each of the user's own worktrees up to date with its base branch, then remove the worktrees whose work is integrated. The steps always run in the order **rebase → prune**, whatever the order of the arguments.

## Arguments

- A comma-separated list of `rebase`, `prune` selects the steps. With no list, run both. `prune` alone is valid: rebase only makes more worktrees prunable.
- For any other argument, stop and ask.

## Rules

- Run the scripts with `bash`, from the session's worktree. They keep their files in `<git common dir>/worktree-refresh/<date>/`.
- Uncommitted work stays where it is. A worktree with any change, untracked files included, is skipped: no WIP commit, no stash.
- The user pushes. The skill only prints the push commands.
- The backup refs `refs/backup/rebase-<date>/<branch>` stay. Only the user deletes them.
- The session's worktree is moved last, and it is never removed.

## 1. Rebase

This step needs no approval: each branch tip goes into a backup ref before the branch moves.

1. **Plan.** Run `bash ${CLAUDE_SKILL_DIR}/scripts/plan.sh`. It runs `git fetch --prune origin`, gives each worktree one action, writes `plan.tsv`, and prints it.

   | Action | Meaning |
   |---|---|
   | `skip` | The default branch or `master`, no branch, locked, a rebase or merge in progress, uncommitted changes, or not the user's branch. The note says which. |
   | `none` | Already up to date with its base. |
   | `drop` | Merged PR, and the branch has no commit outside the PR head. The branch becomes `origin/<base>`, with no replay. |
   | `rebase` | All other branches: `git rebase origin/<base>`. |

   Column `how` is the source of the base: `pr` (the PR base), `pr-chain` (the base of a merged PR, followed up the merged PRs to a live branch), `cherry` (no PR: the default branch or the live `release/*` branch that already has the most commits of the branch).

   Show the plan to the user as a table, then go on.

2. **Move.** Run `bash ${CLAUDE_SKILL_DIR}/scripts/rebase.sh <plan.tsv>`. It writes `status.tsv`. Result per worktree: `done`, `conflict` (the rebase stopped), `error`, or `skip` (the worktree changed after the plan). Column `old` is the branch tip before this rebase.

3. **Conflicts.** For the `conflict` rows:
   - One row: resolve it yourself, as [references/conflicts.md](references/conflicts.md) says.
   - Two or more rows: run the Workflow with `scriptPath` `${CLAUDE_SKILL_DIR}/scripts/resolve-conflicts.js`. The invocation of this skill is the user's opt-in to this workflow. Per worktree, a resolver agent finishes the rebase, then a read-only verifier agent tries to refute the result. Args, with one task per `conflict` row and the values from its columns:

     ```json
     {"policy": "${CLAUDE_SKILL_DIR}/references/conflicts.md",
      "tasks": [{"path": "<path>", "branch": "<branch>", "base": "<base>", "old": "<old>"}]}
     ```

   Done when no worktree of `status.tsv` has a rebase in progress.

4. **Checks.** Only in the worktrees where conflicts were resolved, one worktree at a time:
   1. Install the dependencies: run only the install command of the repository's `pre-start` hook, by its name: `wt -C <path> hook pre-start <name>`. `wt hook show pre-start` lists the names.
   2. Run the commands of the `Done means` section of the repository's `AGENTS.md`. The changed files are `git diff --name-only origin/<base>...HEAD`.

   A failure goes into the report as it is. Its fix is more than conflict resolution, so it is out of scope.

5. **Push commands.** Run `bash ${CLAUDE_SKILL_DIR}/scripts/push-commands.sh <status.tsv>`. It prints a `git push --force-with-lease` command for each branch with an open PR that the skill moved today, and the backup cleanup command. A branch whose remote has commits that no local tip has gets a `#` warning instead of a command. Mark each command whose verifier verdict is not ok, or whose checks failed.

Done when each row of the plan has a final state (skipped, up to date, dropped, rebased, resolved, aborted, or error), each resolved worktree has its check results, and the output of `push-commands.sh` is collected.

## 2. Prune

1. Run `bash ${CLAUDE_SKILL_DIR}/scripts/prune-prep.sh`. It lists the candidates of `wt step prune --dry-run`: worktrees (detached ones too) and local branches whose work is in the default branch. wt already skips dirty, locked and main worktrees, and worktrees younger than one day. For each candidate, the script copies `.scratch/` to `<parent of the main worktree>/scratch-archive/<date>/<branch>/` and checks the copy, and it lists the other gitignored files that are not build output.
2. Show the candidates, the archive results, and the gitignored files. Wait for the user's explicit yes. A general yes covers only the candidates with a complete archive. Remove a candidate with `ARCHIVE INCOMPLETE` only when the user names it.
3. Remove exactly the approved candidates, minus the session's worktree: `wt remove --foreground -y <path or branch>...` (the path for a worktree, the branch for a branch-only candidate). This list is what the user saw: `wt step prune` itself selects again at run time, and it removes the session's worktree. Removal is slow (about 1.5 GB of `node_modules` per worktree): run the command in the background and wait for its completion. With no candidate left in the list, run nothing: `wt remove` without a target removes the current worktree.

Done when each approved candidate is removed, or its failure is reported.

## Final report

In the language of the conversation, one row per worktree:

- skipped, and why;
- dropped to `<base>`;
- rebased onto `<base>`, N commits ahead;
- conflicts resolved: the decisions, the verifier verdict, the check results;
- pruned.

Then the push commands of the branches that still exist, the open PRs (`pr` column of `plan.tsv`) whose branch was pruned: their work is already in the base, and the backup cleanup command.
