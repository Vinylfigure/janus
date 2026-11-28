<!-- GENERATED FILE — mirrors CLAUDE.md for the agents.md convention.
     Do not hand-edit; regenerate with scripts/generate-agents-md.sh.
     verify.sh full fails the build if this drifts from CLAUDE.md (#22). -->

> Not Claude Code? Its hooks and slash commands do not run for you: run `scripts/verify.sh quick <file>` after each edit and `scripts/verify.sh full` before claiming done, read procedures from `.claude/skills/<name>/SKILL.md`, and record lessons in `.claude/memory/LEARNINGS.md` yourself.

# Janus (template)

Concept budget: 1 bullet = 1 concept, ≤20 concepts in this file — a workspace
heuristic well inside the platform's own <200-line target, not a substitute for
it. `/evolve` must merge or retire a rule before adding past the cap; `/doctor`
rightsizes independently. Details live in skills — they load on demand; this
file is always in context, so every line must earn it, and a line the codebase
already shows earns nothing.

## Prime directives

- Plan before code: for non-trivial work, use plan mode.
- Never claim done without a closed loop: run `/verify-loop` or the `verifier` agent.
- When corrected, or when verification fails, a lesson exists — run `/reflect` before the session ends.
- Before a complex task, name the most likely failure mode in one line — a wrong prediction is `/reflect` material.
- Verify with a fresh context: the `verifier` agent judges a change better than the thread that wrote it. Delegate other work only when it is parallel.
- One task per session: parallel work goes to separate worktree sessions (`claude --worktree`), never the main checkout.
- Conduct, don't wait: act on the session-start status; when the user states a goal, propose the route — skills, order, and modality (inline / plan / worktrees / loop / heartbeat). Escalation is proposed, never silent; slash commands are shortcuts, never prerequisites.

## Project facts

<!-- janus:facts:start -->
- App stack: NOT BOOTSTRAPPED — run /bootstrap to specialize this scaffold.
- Template plumbing is wired: `scripts/verify.sh quick|full` (full runs the loop-manifest check `scripts/check-loops.sh`, the ledger-aging report `scripts/check-ledger-aging.sh`, the AGENTS.md drift gate `scripts/generate-agents-md.sh --check`, then the hook fixture suite `scripts/test-hooks.sh`; CI runs `verify.sh full` on every PR).
<!-- janus:facts:end -->

## Learned rules

<!-- janus:rules:start -->
<!-- Populated only by /evolve. Cap: 12 rules. Each cites a LEARNINGS.md id. -->
- Aggregator claims, fetch summaries, and subagent reports are leads, never evidence — confirm claims verbatim against a primary source before adopting or citing. (L-005)
- After changing a convention, grep the whole repo for the old wording and reconcile every hit before claiming consistency. (L-007)
- Disciplines may be designed up front, but a mechanism — tool, file, cap, fallback — enters the scaffold only after dogfooded use demonstrates the need. (L-014)
- Before encoding a mechanism, check whether the platform provides it natively; encode only the discipline the scaffold adds on top. (L-015)
- Before presenting a plan, run an adversarial pass over scale, concurrency, and headless/no-user behavior, and pair every failure found with a fix, not a risk note. (L-008)
<!-- janus:rules:end -->

## Gotchas

- `scripts/test-hooks.sh` asserts *literal* component-map counts in `docs/ARCHITECTURE.md` and that every `*.sh` named anywhere in `docs/*.md` exists — adding a skill, hook, or agent, or naming a hypothetical script in prose, fails CI unless the docs change in the same commit.
- Auto memory never leaves the machine that wrote it, so the headless heartbeat and every cloud session start with an empty ambient tier — only the git-tracked ledger travels.
