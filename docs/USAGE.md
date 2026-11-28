# Using Janus

The operator's guide. [ARCHITECTURE.md](ARCHITECTURE.md) explains *why* the
pieces exist; [SELF-IMPROVEMENT.md](SELF-IMPROVEMENT.md) specs the memory
system; this document is *how you drive it* — though mostly, it drives.

**You never need to memorize the command vocabulary.** Every skill carries a
trigger description, so Claude proposes the right one when the situation
matches, and each side-effect skill confirms with you before doing anything
irreversible. Every `/command` in this doc is an escape hatch, not a
prerequisite.

## Session zero: starting a project

1. **Create the repo.** From any existing Janus project, say you want to start
   a new project and let `/replicate` interview you (it confirms name,
   visibility, and location before creating anything) — portable learnings are
   inherited, so each generation starts smarter. GitHub's **Use this template**
   button also works but copies files only: none of the heredity transforms
   run and the memory loop starts dead (L-039), so have the child's first
   session run `/replicate retrofit` — the session-start status detects the
   un-replicated copy and says so.
2. **Open a session.** `cd` into the clone, run `claude`. The session-start
   status says the scaffold is not bootstrapped, and Claude proposes
   `/bootstrap`.
3. **Bootstrap.** It detects your stack (or interviews you for one), wires
   `scripts/verify.sh` to your real formatter/linter/tests, and *proves* the
   loop closes — you'll see a passing full run and a deliberately-broken
   edit get caught. From this moment every edit is checked automatically.
4. **State your first goal in plain words.** Tell Claude what you want to
   build — and say how experienced you are with the domain while you're at
   it; fuzzy requirements are its cue to interview you rather than assume.
   For anything non-trivial it will propose plan mode: explore, plan with
   explicit "done means" and unknowns, sign-off, build, verify. The Stop hook closes the day by asking for
   `/reflect` if the session logged lessons.

## How the scaffold drives

CLAUDE.md's conductor directive makes Claude act on the session-start status
and propose the route — skills, order, and *modality* — whenever you state a
goal. What fires when:

| Skill | Claude reaches for it when… | Nudged by | Confirms before |
|---|---|---|---|
| `/bootstrap` | the facts block says NOT BOOTSTRAPPED | session-start line | — |
| `/verify-loop` | any "done" claim is near | per-edit hook runs the quick check anyway | — |
| `/reflect` | a correction happened or the session ends | **Stop hook blocks once** when signals exist · leftover signals resurface at session start | — |
| `/evolve` | between tasks with ripe learnings | session-start ripe count · heartbeat | **CLAUDE.md edits** (headless: PR) |
| `/recalibrate` | the status says recalibration is stale, or a documented practice misbehaves | session-start stale line · heartbeat | — (writes candidates + stamp only) |
| `/replicate` | you want a new project from this scaffold | — | **name/visibility/path** before creation |
| `/add-skill` | a procedure got repeated or explained twice | `/evolve` promotes procedure-shaped lessons | — (retire before adding) |
| `/decision-lock` | a discussion resolves a product/design question ("lock this") | — | — (append-only to docs/DECISIONS.md; amendments cite the superseded ID) |

**The modality ladder** — Claude proposes the level that fits the observable
shape of the work, and escalation is always proposed, never silent:

- answerable in this session → just do it inline (inner loop has your back)
- multi-file or risky → plan mode
- genuinely independent tracks → separate worktree sessions (`claude --worktree`, or `/batch`)
- long-running and pollable (CI, a flaky migration) → a `/loop` or `/goal` loop
- calendar cadence, no session open → the heartbeat routine (below)

## The daily rhythm

- **Non-trivial work starts in plan mode** (Shift+Tab twice, or `/plan`).
  Trivial one-file changes: just ask; the inner loop has
  your back.
- **Let the inner loop work.** After every edit, the PostToolUse hook runs the
  quick check and feeds failures straight back to Claude. You don't need to
  paste lint errors — they arrive automatically.
- **When requirements are fuzzy, say so and let Claude interview you.**
  Disclosing your experience level ("I've never touched OAuth") changes what
  it explains vs. assumes. Plans name their unknowns and how each resolves.
- **Before accepting "done", demand the loop be closed**: `/verify-loop`
  (iterates to green against a runnable check, max 5 rounds) or the
  `verifier` agent (adversarial: runs the suite *plus* probes the change
  directly, and only passes on pasted evidence).
- **Deferred work is filed, not remembered.** `task:` and `question:` are
  plain GitHub issue labels: a `task:` issue carries leftover work with its
  done-means, a `question:` issue a decision waiting on you. The
  session-start status counts both; nothing consumes them automatically.
- **Ship when ready**: push the branch and open the PR in the same session.
  Once `verify` passes on its current head, `merge-when-green` merges it.
  It holds instead — and waits for you — when the PR is a draft, carries a
  `hold`, `do-not-merge`, `question:` or `loop:hold` label (any case), comes
  from a fork, targets another branch, changes more than 100 files, or
  touches `.github/`, `.claude/settings*.json`, `.claude/hooks/` or
  `scripts/merge-gate.sh`. A held PR reaches the gate again when it leaves
  draft, loses a label, or gets a new push; you can also merge it yourself.
  After each merge it makes, the job re-runs `verify` on `main`. In a local
  terminal, Claude Code's built-in `/ship` can also work review feedback and
  failing checks; it is not available in cloud sessions.

## Session rituals (the self-learning loop)

You mostly don't have to think about this — the hooks do:

- Every prompt that *looks like a correction* ("no, that's wrong…") is
  silently logged. Every verification failure is silently logged.
- **When you stop a session that logged signals, the Stop hook blocks once**
  and asks Claude to run `/reflect`. That's not an error — it's the system
  refusing to waste an expensive lesson. Let it run; it takes seconds and
  writes one-concept rules to `.claude/memory/LEARNINGS.md` (or states why
  there was no lesson).
- **When the session-start line says learnings are ripe** ("N with
  Evidence ≥ 2"), Claude proposes `/evolve` between tasks. It promotes stable
  lessons into `CLAUDE.md` rules or new skills, retires contradicted rules,
  and enforces the budgets — asking you before it touches CLAUDE.md. This is
  how corrections compound instead of repeating.

You can also run `/reflect` manually any time something surprising happened —
don't wait for the nudge.

## Memory operations

- **Read the ledger** at `.claude/memory/LEARNINGS.md`. Entries are
  append-only and marked, never deleted: `candidate` → `promoted:*` /
  `retired`, plus `inherited` in children.
- **Auto memory is the ambient tier**: Claude Code natively keeps
  machine-local notes per repo — browse or toggle them with `/memory`.
  `/reflect` harvests the shareable repo-truths from there into the
  git-shared ledger; machine-local trivia stays local.
- **Nothing promotes on one occurrence.** Evidence ≥ 2 (or your explicit
  confirmation) is the bar. If you *know* a lesson is right after one
  occurrence, say so and `/evolve` will take your word as evidence.
- **`Scope: portable` is a promise** — true in any repository. These entries
  are what `/replicate` carries into children. Judge harshly.
- **The budgets are load-bearing**: CLAUDE.md ≤20 concepts, ≤12 learned
  rules, and skills retired before new ones are added. When `/evolve` refuses to add without retiring, that's
  the design working, not a limitation to remove (rationale in
  [ARCHITECTURE.md](ARCHITECTURE.md#the-capacity-budget-rationale)).
- **Recalibration keeps encoded practices honest**: `/recalibrate` re-verifies
  the scaffold's conventions against primary sources — the Claude Code docs
  and changelog, `claude.com/blog`, Anthropic's engineering blog, the
  agent-skills spec — and files drift as candidate ledger entries; `/evolve`
  still decides what changes. The gate is method, not publisher: a claim
  counts when you have read the verbatim quote, and a fetch summary never
  does. `.claude/memory/sources-seen.md` records what was read and when, so
  dated articles are read once while docs pages are re-read every run. You
  don't schedule it in your head: the session-start line nudges when the last
  run (`.claude/memory/recalibrated-at`, committed) is more than 30 days old,
  and the heartbeat can run it for you.

## The heartbeat (autonomous maintenance)

For calendar-cadence upkeep with no session open, create a weekly cloud
routine once — just ask Claude: *"schedule a weekly maintenance heartbeat"*
(`/schedule` creates it conversationally; routines run headless in
Anthropic's cloud and survive your laptop being closed). The prompt that
works:

> Run /recalibrate. If the ledger then reports entries at Evidence >= 2, run
> /evolve. Deliver every change as a PR — never commit to the default branch.

`/bootstrap` records the loop decision as its closing step, so every child
leaves session zero with the loops declared rather than remembered.

**Every expected automation is declared in `.github/loops.yaml`** — the git
source of truth the platform's routine state is compared against.
Reconciliation is detect-only: `scripts/check-loops.sh` enforces the schema
(in `verify.sh full` and CI). Arming a routine and flipping its entry to
`enabled: true` + `armed_by` happen in the same session (L-048); flipping it
back in a PR is the declarative kill switch. A scheduled run that calls a
skill declaring `allowed-tools` or hooks needs `Skill(<name>)` in
`permissions.allow`, or the run stops to ask.

Two design points make this safe:

- **Headless gates degrade to PRs.** `/evolve` never touches the
  default branch without a user; the PR review *is* the confirmation.
- **Loops trigger; skills encode quality** (the official loops guidance).
  The heartbeat only decides *when* — what "verified" and "promotable" mean
  live in the skills, same as in interactive sessions.

## Scaling up

- **Parallel workstreams**: launch each independent track in its own native
  worktree with `claude --worktree <name>`, or let `/batch` split and fan the
  work out. **One task per session** — never multiplex tracks in one
  conversation. Every worktree carries the full scaffold (`.claude/` is
  in-tree). Merge only tracks that verified green.
- **Use a fresh reviewer, not a habit of delegating**: run `verifier` before
  you believe "done" and `memory-curator` inside `/evolve` — a fresh context
  judges better than self-review. Handing ordinary work to a subagent does
  not improve the answer and costs tokens.
- **New procedures become skills**: when you catch yourself giving the same
  multi-step instructions twice, Claude should propose `/add-skill` — paying
  for it by retiring something. Rules go to CLAUDE.md; procedures become skills.

## Many repos

The template ships no orchestrator. Each repo carries this scaffold and its
own ledger; cross-repo upkeep uses the platform's scheduled tasks. The
fleet layer that used to live here (attention protocol, merge engine,
dashboard, weekly harvest) was removed on 2026-11-28 — its specs are under
`docs/archive/`. Children still ship the @claude-gated workflow
(`.github/workflows/claude.yml`), inert until the repo has a
`CLAUDE_CODE_OAUTH_TOKEN` secret.

## Replication and lineage

- `/replicate <name>` stamps a child repo (GitHub template path or local
  fallback), copies the parent's promoted portable ledger entries in as
  `Status: inherited` (candidates stay behind), rewrites identity, leaves the child's recalibration
  clock unset (the staleness nudge fires honestly once the child bootstraps),
  and hands off to the child's `/bootstrap`. `/replicate retrofit` applies the
  same transforms in place to a copy that skipped them.
- Children **re-earn** promotion: inherited entries need fresh evidence in
  the child before `/evolve` promotes them there. The parent's
  already-promoted rules are the one exception — they arrive active in the
  child's rules block, and for exactly that reason each one needs your
  explicit yes during `/replicate`: the generation boundary is a review
  gate against inheriting a bad (or poisoned) rule unreviewed.
- Children **stay on the baseline** once they opt in. `baseline.txt` lists
  the files every child carries verbatim (skills, agents, hooks, scaffold
  scripts and docs — not `CLAUDE.md`, `verify.sh`, settings, the ledger or
  workflows). When one of those changes on a green `main`, Janus's daily
  `release-baseline` job tags `baseline-vN`. A child with a `.janus-baseline`
  lock runs `sync-baseline` daily: it applies the newest tag with
  `scripts/sync-baseline.sh`, opens a `baseline/<tag>` PR and dispatches
  `verify` on it, and `merge-when-green` merges it. After adoption, files the
  child edited are kept, never overwritten; the PR then carries `hold` and
  lists them. A release that removes a file also holds, so you see every
  deletion before it lands. A PR that changes `.claude/hooks/` or `scripts/merge-gate.sh`
  holds too, because those paths are protected.
- **To opt an existing child in** (once per repo, by hand or in a session):
  copy `scripts/sync-baseline.sh`, `scripts/merge-gate.sh` and the
  `sync-baseline`, `merge-when-green`, `release-baseline` and `verify`
  workflows from Janus (`release-baseline` does nothing in a child; the
  synced tests expect it),
  add a `.janus-baseline` file containing the line `upstream <owner>/janus`,
  and turn on **Settings > Actions > General > Workflow permissions > Allow
  GitHub Actions to create and approve pull requests**. The first sync is an
  adoption PR held for your review. Adoption overwrites local copies of
  baseline files, which is why it holds. It only adds and updates: files the
  template has since retired (such as the old `ship` or `work-loop` skills)
  stay until you delete them, because nothing records that the child had them. Workflow files never sync — a workflow's
  own token cannot write them — so a change to one is copied by hand.
  A child stamped before 2026-11-28 still runs the old fleet layer, so its
  opt-in PR must also delete what Janus removed then (the merge engine,
  attention and fleet scripts, weekly learning, their workflows, issue
  forms and docs, and the `ship`, `plan-feature`, `worktree-parallel` and
  `work-loop` skills). Its `seatbelt` check then fails by design, since the
  PR removes that gate: merge the opt-in PR yourself. The first pilot child's opt-in PR
  is the worked example.
- Improving Janus itself is just feature work (see the dogfooding rules in
  [SELF-IMPROVEMENT.md](SELF-IMPROVEMENT.md#improving-janus-itself-dogfooding)),
  and `scripts/verify.sh full` keeps the hook plumbing honest in CI.

## Troubleshooting

- **Hook didn't fire?** Hooks need the workspace trusted (accept the trust
  dialog) and `jq` installed — without `jq` they degrade to silent no-ops.
  `claude --debug` shows hook execution.
- **Skill didn't auto-fire?** State the situation in plain words ("I think
  this is done", "we keep explaining this procedure") and Claude should
  propose the skill; if not, the slash command always works — and the
  description probably needs sharper trigger wording, which is itself a
  `/reflect` lesson.
- **Quick check too slow?** It runs on *every* edit; keep it under ~10s. Move
  anything slower into the `full` arm.
- **Stop nudge felt wrong?** It fires at most once per session and only when
  signals exist. If the signal was a false positive (the correction regex is
  deliberately loose), Claude just states "no lesson" and stops — cost: one
  sentence.
