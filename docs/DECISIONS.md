# Decisions

Append-only log of resolved product/design decisions. Amend by appending a
new entry that cites the superseded ID — never by editing history.

## DL-001 · 2026-08-16 · Janus grows its own child-ledger harvest pass for reverse heredity

- Context: Child→parent learning flow was manual (`docs/AUDIT-2026-08.md`
  §6.5). Question was whether the overlord survey's memory-health column is
  a sufficient reverse-heredity mechanism, or whether janus should grow its
  own harvest pass — e.g. `/recalibrate` reading child ledgers via the L-044
  cross-sibling evidence rule.
- Decided by: operator (Vinylfigure), via comment on issue #21.
- Decision: janus grows its own harvest pass — `/recalibrate` reads child
  ledgers, applying the L-044 cross-sibling evidence rule. The overlord
  survey's memory-health column stays as a downstream view, not the
  mechanism itself.
- Supersedes: none.

## DL-002 · 2026-08-21 · Human Attention Protocol v1: sparse labels, versioned by label, states derived

- Context: the operator runs ~9 parallel agent work streams and loses track
  of what needs their attention, especially on the phone. Research (janus#42,
  overlord#68, overlord#127, janus#31) established the missing layer is a
  formal human-attention protocol, and janus#42 proved the cost of an
  informal one: the work loop consumed a `question:`-labeled issue and built
  one branch of an unanswered decision. The question was how to make
  attention machine-readable without a second source of truth.
- Decided by: operator (Vinylfigure), via the overlord-ui architecture
  review, 2026-08-21.
- Decision: type (idea / task / question) is separate from state (inbox /
  ready / working / verifying / human_check / done / held / blocked). Labels
  stay sparse — `inbox:`, `task:`, `question:`, `human-check:`, `loop:hold` —
  and the protocol defines which combinations are legal. The protocol version
  is the `janus:v1` label, applied by every issue form (a hidden body comment
  cannot version form-created issues: GitHub Issue Forms display markdown
  elements but do not submit them into the body; a label is also structurally
  queryable). Stable body headings are the v1 API; task dependencies are an
  explicit `Blocked by` field, never prose references. Human action results
  are lifecycle events encoded as canonical comments
  (`<!-- janus:decision:v1 -->`, `<!-- janus:human-check:v1 -->`) plus label
  transitions. Readers of a future v2 must tolerate v1, and migration never
  silently alters an unresolved human decision. Full text: docs/ATTENTION.md.
- Supersedes: none.

## DL-2026-09-07-weekly-learning · A separate weekly implementation pipeline

- Decided by: operator, actionable cards follow-up plan decisions.
- Decision: keep the ordinary Janus work-loop paused. A distinct Monday 09:47 UTC child-ledger harvest validates evidence and delivers one bounded improvement through a PR under the shared effect policy, resuming an existing operation first. Generic recalibrate remains candidate-only. Product and authority decisions remain human-owned.
- Supersedes: no standing work-loop pause; adds the implementation owner after DL-001 harvest discovery.

## DL-2026-11-28-baseline-prune · The template carries no fleet layer

- Context: the template had grown an orchestration layer (attention
  protocol, merge engine and effect policy, signed approvals, fleet
  dashboard, weekly child-ledger harvest, work loop) that was hard-coded to
  one operator's fleet and copied into every stamped child. Its loops were
  not running: the work loop was paused after about 20 firings consumed
  nothing, the weekly harvest had failed or skipped since 2026-09-08, and
  `/recalibrate` had never completed a run. About half the file changes in
  this repo since August were to that machinery, each needing operator
  approval.
- Decided by: operator (Vinylfigure), in session, 2026-11-28.
- Decision: Janus is a small baseline — verify loop, learnings ledger, and
  the skills that serve them. The fleet layer is removed; its specs are kept
  under `docs/archive/` and its code in git history up to commit `4e314e2`.
  The `ship`, `plan-feature`, `worktree-parallel` and `work-loop` skills are
  retired in favour of the platform's own. Cross-repo lessons travel as
  changes to this baseline, not through a harvest pipeline; children inherit
  promoted entries only.
- Supersedes: DL-001 (child-ledger harvest pass), DL-002 as it applies to
  this repo (the Human Attention Protocol's specification no longer lives
  here), DL-2026-09-07-weekly-learning.

## DL-2026-11-28-merge-when-green · PRs merge themselves once verify passes

- Context: with the fleet merge engine removed, nothing merged PRs, and the
  operator asked for work to merge without approving each PR.
- Decided by: operator (Vinylfigure), in session, 2026-11-28 ("so work can
  auto merge").
- Decision: a PR from this repository into the default branch merges when
  `verify` passes on its current head. It waits for the operator when it is
  a draft, carries a hold label, changes more than 100 files, or touches a
  protected path: `.github/`, `.claude/settings*.json`, `.claude/hooks/`,
  or `scripts/merge-gate.sh`. Those are the workflows and repo settings, the
  gate itself, and Claude Code's settings and hooks. After each merge
  the job dispatches `verify` on the default branch.
- Accepted risks: (1) skills, agents, `CLAUDE.md` and the rest of
  `scripts/` merge without review, including `scripts/test-hooks.sh`, so a
  PR can weaken the tests it is judged by; the gate itself cannot be
  weakened that way. (2) Two PRs that each passed alone can merge together
  untested; the post-merge verify on the default branch shows that as a red
  run rather than preventing it. (3) PRs already open when this landed are
  judged by it on their next green run.
- Supersedes: the merge boundary in docs/archive/MERGE-POLICY.md, which
  covered all machinery under scripts, .github and .claude and also held a
  PR whose branch was behind.

## DL-2026-11-28-baseline-sync · Children pull template updates as PRs

- Context: children inherited the template only at stamp time; template
  fixes never reached existing repos (#89).
- Decided by: operator (Vinylfigure), in session, 2026-11-28 ("go do it"
  on #89).
- Decision: `baseline.txt` names the files every child carries verbatim.
  Janus tags `baseline-vN` when one changes on a green commit; an opted-in
  child pulls the newest tag daily and opens a PR with its own token, which
  `merge-when-green` merges. A file the child edited is kept, never
  overwritten, and the PR holds. Workflow files are outside the baseline
  because a workflow's own token cannot write them, and `CLAUDE.md`,
  `verify.sh`, settings and the ledger are outside it because each child
  specializes them.
- Accepted: a child must turn on "Allow GitHub Actions to create and
  approve pull requests" once; first adoption overwrites local copies and
  is a held PR; dispatched verify runs test the branch head rather than
  its merge with the base, and anyone with write access can dispatch one
  to stand in for a red merge-ref run; `.janus-baseline` is not a
  protected path, so a PR that repoints `upstream` merges like any other.
- Supersedes: "Existing children do not auto-update" (docs/SELF-IMPROVEMENT.md).
