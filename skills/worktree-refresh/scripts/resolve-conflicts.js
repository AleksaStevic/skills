export const meta = {
  name: 'worktree-refresh-resolve',
  description: 'Finish the stopped rebases of several worktrees, then try to refute each result',
  phases: [
    { title: 'Resolve', detail: 'one agent per worktree finishes its rebase' },
    { title: 'Verify', detail: 'a read-only agent per worktree tries to refute the result' },
  ],
}

// args: { policy: '<absolute path of references/conflicts.md>', tasks: [{ path, branch, base, old }] }  (old: the branch tip before the rebase)

const REPORT = {
  type: 'object',
  properties: {
    worktree: { type: 'string' },
    branch: { type: 'string' },
    rebaseFinished: { type: 'boolean', description: 'false when the rebase was aborted' },
    commitsAheadOfBase: { type: 'array', items: { type: 'string' }, description: 'oneline of each commit in origin/<base>..HEAD' },
    skippedCommits: { type: 'array', items: { type: 'object', properties: { commit: { type: 'string' }, proof: { type: 'string' } }, required: ['commit', 'proof'] } },
    resolutions: { type: 'array', items: { type: 'object', properties: { file: { type: 'string' }, commit: { type: 'string' }, decision: { type: 'string' }, reason: { type: 'string' } }, required: ['file', 'decision', 'reason'] } },
    concerns: { type: 'array', items: { type: 'string' } },
    verification: { type: 'string', description: 'what you ran and the outcome' },
  },
  required: ['worktree', 'branch', 'rebaseFinished', 'commitsAheadOfBase', 'skippedCommits', 'resolutions', 'concerns', 'verification'],
}

const VERDICT = {
  type: 'object',
  properties: {
    worktree: { type: 'string' },
    ok: { type: 'boolean', description: 'true only when no branch work was lost, no base change was reverted, and nothing is left over' },
    lostBranchWork: { type: 'array', items: { type: 'string' } },
    revertedBaseChanges: { type: 'array', items: { type: 'string' } },
    otherProblems: { type: 'array', items: { type: 'string' } },
    notes: { type: 'string' },
  },
  required: ['worktree', 'ok', 'lostBranchWork', 'revertedBaseChanges', 'otherProblems', 'notes'],
}

const where = t => `Worktree: ${t.path}\nBranch: ${t.branch}\nBase: origin/${t.base}\nOld tip: ${t.old}`

return await pipeline(
  args.tasks,
  t => agent(
    `${where(t)}\n\nA rebase in this worktree stopped on conflicts. Read ${args.policy} and follow it to finish the rebase. Touch no other worktree. Return the structured report.`,
    { label: `resolve:${t.branch}`.slice(0, 60), phase: 'Resolve', schema: REPORT }),
  (report, t) => !(report && report.rebaseFinished) ? { path: t.path, branch: t.branch, report, verdict: null } : agent(
    `You are an independent, skeptical reviewer. Read only: run no git command that writes (add, commit, reset, checkout, switch, rebase, stash) and edit no file. Run every git command as \`git -C ${t.path} ...\`: the shell does not stay in that worktree between commands.

${where(t)}
The rebase of this branch onto origin/${t.base} was just finished. The old tip is the branch tip before the rebase.

The resolver claims:
${JSON.stringify(report, null, 2)}

Try to REFUTE that the result is correct:
1. Lost branch work. Each hunk of \`git diff origin/${t.base}...${t.old}\` is present in \`git diff origin/${t.base} HEAD\`, or origin/${t.base} already has it in the same or an evolved form: show the proof. Each skipped commit has real proof.
2. Reverted base changes. Does \`git diff origin/${t.base} HEAD\` undo a base change that is not part of the branch's intent?
3. Leftovers. Conflict markers, a rebase still in progress, stray files.
Default to ok=false on any unexplained loss. Report concisely.`,
    { label: `verify:${t.branch}`.slice(0, 60), phase: 'Verify', schema: VERDICT })
    .then(verdict => ({ path: t.path, branch: t.branch, report, verdict })),
)
