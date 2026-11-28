#!/usr/bin/env bash
# Fixture tests for the Janus scaffold plumbing: hook behavior plus
# name-level docs cross-references. This is what `verify.sh full` runs for
# the template repo itself, and what CI runs on every PR.
#
# Behavioral tests run against a sandbox copy of the repo (CLAUDE_PROJECT_DIR
# points at a temp dir), so they never touch the real memory files.
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
FAILS=0

pass() { echo "  ok: $1"; }
fail() { echo "  FAIL: $1" >&2; FAILS=$((FAILS + 1)); }

command -v jq >/dev/null 2>&1 || { echo "test-hooks.sh requires jq" >&2; exit 1; }


echo "== static checks =="
for f in "$ROOT"/.claude/hooks/*.sh "$ROOT"/scripts/*.sh; do
  if bash -n "$f" 2>/dev/null; then pass "bash -n $(basename "$f")"; else fail "bash -n $(basename "$f")"; fi
done
if jq . "$ROOT/.claude/settings.json" >/dev/null 2>&1; then pass "settings.json is valid JSON"; else fail "settings.json is valid JSON"; fi
# Workflow/manifest YAML must at least parse. Skips (never fails) without
# python3+pyyaml — CI's ubuntu runner always has both, so rot cannot merge.
if command -v python3 >/dev/null 2>&1 && python3 -c 'import yaml' 2>/dev/null; then
  for f in "$ROOT"/.github/workflows/*.yml "$ROOT"/.github/loops.yaml; do
    [ -f "$f" ] || continue
    if python3 -c 'import sys, yaml; yaml.safe_load(open(sys.argv[1]))' "$f" 2>/dev/null; then
      pass "yaml parses: $(basename "$f")"
    else
      fail "yaml parses: $(basename "$f")"
    fi
  done
else
  echo "  skip: python3+pyyaml unavailable — YAML parse checks skipped"
fi

echo "== frontmatter (skills + agents) =="
# The quick dispatcher's *) arm exits 0 for every .md, so nothing else in the
# repo would catch a malformed or misspelled frontmatter block. Field sets are
# claims about a moving target — /recalibrate re-verifies them against
# code.claude.com/docs/en/skills and the anthropics/skills spec.
SKILL_FIELDS=" name description when_to_use argument-hint arguments disable-model-invocation user-invocable allowed-tools disallowed-tools model effort context agent background hooks paths shell "
AGENT_FIELDS=" name description tools disallowedTools model permissionMode maxTurns skills mcpServers hooks memory background effort isolation color initialPrompt "
check_frontmatter() {
  local file=$1 allowed=$2 expect=$3 label=$4
  if [ "$(head -1 "$file")" != "---" ]; then fail "$label: no frontmatter opening ---"; return; fi
  local end; end=$(awk 'NR>1 && /^---[[:space:]]*$/{print NR; exit}' "$file")
  if [ -z "$end" ]; then fail "$label: unterminated frontmatter block"; return; fi
  # A stray `---` rule in the body would otherwise pose as the closer and turn
  # prose into "fields", so require the whole region to be frontmatter-shaped:
  # a key, an indented continuation, or a list item.
  local stray; stray=$(sed -n "2,$((end - 1))p" "$file" \
    | grep -vE '^[[:space:]]*$|^[[:space:]]|^-[[:space:]]|^[a-zA-Z][a-zA-Z0-9_-]*:' | head -1)
  if [ -n "$stray" ]; then fail "$label: unterminated frontmatter block (body text before closing ---: '${stray:0:40}')"; return; fi
  local bad=""
  while IFS= read -r key; do
    case "$allowed" in *" $key "*) ;; *) bad="$bad $key" ;; esac
  done < <(sed -n "2,$((end - 1))p" "$file" | grep -oE '^[a-zA-Z][a-zA-Z0-9_-]*:' | tr -d ':')
  if [ -n "$bad" ]; then fail "$label: unknown frontmatter field(s):$bad"; else pass "$label: frontmatter fields known"; fi
  local declared; declared=$(sed -n "2,$((end - 1))p" "$file" | sed -n 's/^name:[[:space:]]*//p' | tr -d '"'"'"' ')
  if [ -z "$declared" ] || [ "$declared" = "$expect" ]; then pass "$label: name matches path"; else fail "$label: name '$declared' != '$expect'"; fi
}
for d in "$ROOT"/.claude/skills/*/; do
  check_frontmatter "$d/SKILL.md" "$SKILL_FIELDS" "$(basename "$d")" "skill $(basename "$d")"
done
for f in "$ROOT"/.claude/agents/*.md; do
  check_frontmatter "$f" "$AGENT_FIELDS" "$(basename "$f" .md)" "agent $(basename "$f" .md)"
done

echo "== model tiers: gates are never cheapened =="
# docs/MODEL-TIERS.md's load-bearing rule, at the top of the enforcement ladder
# because prose asking nicely would not survive the next tidy-up. A gate judges
# whether OTHER work is correct, so it must inherit the session's model: pinning
# one can only cap a session the operator deliberately escalated (Fable 5 for a
# hard plan), and pinning a cheap one buys headroom by rubber-stamping.
gate_file() {
  case $1 in
    verifier) echo "$ROOT/.claude/agents/verifier.md" ;;
    *) echo "$ROOT/.claude/skills/$1/SKILL.md" ;;
  esac
}
for g in verify-loop goal-review evolve dispatch verifier; do
  f=$(gate_file "$g")
  if [ ! -f "$f" ]; then pass "gate $g absent from this repo (skipped)"; continue; fi
  end=$(awk 'NR>1 && /^---[[:space:]]*$/{print NR; exit}' "$f")
  fm=$(sed -n "2,$((end - 1))p" "$f")
  if printf '%s\n' "$fm" | grep -qE '^model:'; then
    fail "gate $g pins a model — gates inherit the session model (docs/MODEL-TIERS.md)"
  else
    pass "gate $g inherits the session model"
  fi
  if printf '%s\n' "$fm" | grep -qE '^effort:[[:space:]]*xhigh[[:space:]]*$'; then
    pass "gate $g declares effort: xhigh"
  else
    fail "gate $g must declare 'effort: xhigh' (docs/MODEL-TIERS.md)"
  fi
done

echo "== docs consistency (name-level) =="
# Keeps docs/ honest about the tree: names, paths, and counts only — semantic
# accuracy stays on SELF-IMPROVEMENT.md rule 1 and /recalibrate.
if [ ! -f "$ROOT/docs/ARCHITECTURE.md" ]; then
  echo "  skip: no docs/ARCHITECTURE.md (docs pruned — checks opt out)"
else
  for d in "$ROOT"/.claude/skills/*/; do
    name=$(basename "$d")
    if grep -q -- "/$name" "$ROOT/docs/USAGE.md"; then pass "skill /$name in USAGE.md"; else fail "skill /$name missing from docs/USAGE.md — add a trigger-table row"; fi
  done
  for f in "$ROOT"/.claude/hooks/*.sh; do
    b=$(basename "$f")
    if grep -q "$b" "$ROOT/docs/ARCHITECTURE.md"; then pass "hook $b in ARCHITECTURE.md"; else fail "hook $b missing from docs/ARCHITECTURE.md hook table"; fi
  done
  for f in "$ROOT"/.claude/agents/*.md; do
    a=$(basename "$f" .md)
    if grep -q "$a" "$ROOT/docs/ARCHITECTURE.md"; then pass "agent $a in ARCHITECTURE.md"; else fail "agent $a missing from docs/ARCHITECTURE.md"; fi
  done
  for t in $(grep -ohE '[A-Za-z0-9_.-]+\.sh' "$ROOT"/docs/*.md | sort -u); do
    if [ -f "$ROOT/scripts/$t" ] || [ -f "$ROOT/.claude/hooks/$t" ]; then pass "docs script ref $t exists"; else fail "docs reference $t but no such file in scripts/ or .claude/hooks/"; fi
  done
  # recalibrated-at is deliberately absent from this list: it is written only
  # by a completed /recalibrate run (L-020), so its absence is a valid state.
  for p in .github/workflows/verify.yml .github/workflows/merge-when-green.yml .github/workflows/sync-baseline.yml .github/loops.yaml .github/CODEOWNERS \
           .claude/settings.json .claude/memory/LEARNINGS.md .claude/memory/sources-seen.md; do
    if [ -e "$ROOT/$p" ]; then pass "component-map path $p exists"; else fail "component-map path $p missing from tree"; fi
  done
  # Template-only files: a child that syncs from Janus (.janus-baseline) does not carry them.
  if [ ! -f "$ROOT/.janus-baseline" ]; then
    for p in baseline.txt .github/workflows/release-baseline.yml; do
      if [ -e "$ROOT/$p" ]; then pass "component-map path $p exists"; else fail "component-map path $p missing from tree"; fi
    done
  fi
  n=$(ls "$ROOT"/.claude/hooks/*.sh 2>/dev/null | wc -l | tr -d ' ')
  if grep -qE "hooks/ +$n shell hooks" "$ROOT/docs/ARCHITECTURE.md"; then pass "component-map hook count is $n"; else fail "component map hook count != $n (expected line matching 'hooks/ +$n shell hooks')"; fi
  n=$(ls -d "$ROOT"/.claude/skills/*/ 2>/dev/null | wc -l | tr -d ' ')
  if grep -qE "skills/ +$n skills" "$ROOT/docs/ARCHITECTURE.md"; then pass "component-map skill count is $n"; else fail "component map skill count != $n (expected line matching 'skills/ +$n skills')"; fi
  n=$(ls "$ROOT"/.claude/agents/*.md 2>/dev/null | wc -l | tr -d ' ')
  if grep -qE "agents/ +$n subagents" "$ROOT/docs/ARCHITECTURE.md"; then pass "component-map agent count is $n"; else fail "component map agent count != $n (expected line matching 'agents/ +$n subagents')"; fi
fi

echo "== kept files name only paths that exist =="
# A removal that leaves a skill, agent, workflow or doc pointing at a deleted
# script, workflow or skill stays green everywhere else (L-007, observed
# 2026-11-28). History files are exempt: the ledger, the decisions log and
# docs/archive/ describe the past on purpose.
dangling_refs() {
  local base=$1; shift
  grep -ohE '(scripts/[A-Za-z0-9_.-]+\.(sh|mjs|py|json)|\.github/workflows/[A-Za-z0-9_.-]+\.yml|\.claude/(hooks/[A-Za-z0-9_.-]+\.sh|skills/[a-z0-9-]+/SKILL\.md|agents/[a-z0-9-]+\.md))' "$@" 2>/dev/null \
    | sort -u | while IFS= read -r ref; do [ -e "$base/$ref" ] || echo "$ref"; done
}
d=$(dangling_refs "$ROOT" "$ROOT/CLAUDE.md" "$ROOT/README.md" "$ROOT"/.claude/skills/*/SKILL.md "$ROOT"/.claude/agents/*.md \
      "$ROOT"/.claude/rules/*.md "$ROOT"/.github/workflows/*.yml "$ROOT/.github/loops.yaml" "$ROOT/.github/CODEOWNERS" \
      $(ls "$ROOT"/docs/*.md 2>/dev/null | grep -v '/DECISIONS\.md$'))
[ -z "$d" ] && pass "no kept file names a missing script, workflow, hook, skill or agent path" || fail "kept files name paths that do not exist: $(echo $d)"
# Red-first proof the check can fail: a planted reference to a missing script.
PLANT=$(mktemp)
printf 'run scripts/no-such-script.sh and .github/workflows/no-such.yml\n' > "$PLANT"
d=$(dangling_refs "$ROOT" "$PLANT"); rm -f "$PLANT"
[ "$(echo "$d" | wc -l | tr -d ' ')" = "2" ] && pass "dangling-path check detects planted references" || fail "dangling-path check detects planted references (got: $d)"

echo "== sandbox setup =="
SANDBOX=$(mktemp -d)
trap 'rm -rf "$SANDBOX"' EXIT
mkdir -p "$SANDBOX/.claude" "$SANDBOX/scripts"
cp -r "$ROOT/.claude/hooks" "$SANDBOX/.claude/hooks"
cp -r "$ROOT/.claude/memory" "$SANDBOX/.claude/memory"
cp "$ROOT/CLAUDE.md" "$SANDBOX/CLAUDE.md"
rm -f "$SANDBOX/.claude/memory/.session-signals" "$SANDBOX/.claude/memory/.nudged-"*
printf '#!/usr/bin/env bash\nexit 0\n' > "$SANDBOX/scripts/verify.sh"
chmod +x "$SANDBOX/scripts/verify.sh"
export CLAUDE_PROJECT_DIR="$SANDBOX"
SIGNALS="$SANDBOX/.claude/memory/.session-signals"
pass "sandbox at $SANDBOX"

echo "== prompt-signal.sh =="
echo '{"prompt":"please add a login page"}' | "$SANDBOX/.claude/hooks/prompt-signal.sh"
[ ! -f "$SIGNALS" ] && pass "normal prompt logs nothing" || fail "normal prompt logs nothing"
echo '{"prompt":"no, that is wrong, undo that"}' | "$SANDBOX/.claude/hooks/prompt-signal.sh"
grep -q '^correction:' "$SIGNALS" 2>/dev/null && pass "correction prompt logs a signal" || fail "correction prompt logs a signal"
# Enriched signal: keyword and excerpt travel with the timestamp, so a later
# session can tell WHY it fired (a bare timestamp forced guessing — L-031).
line=$(grep '^correction:' "$SIGNALS" 2>/dev/null | tail -1)
printf '%s' "$line" | grep -qi ':no,:' && pass "correction signal carries matched keyword" || fail "correction signal carries matched keyword (got: $line)"
printf '%s' "$line" | grep -qi 'no, that is wrong' && pass "correction signal carries prompt excerpt" || fail "correction signal carries prompt excerpt (got: $line)"
# Author id rides as the LAST field, "-" when absent (L-031: a signal carries
# its cause AND its author).
rm -f "$SIGNALS"
echo '{"session_id":"sess-fixture","prompt":"no, undo that"}' | "$SANDBOX/.claude/hooks/prompt-signal.sh"
line=$(grep '^correction:' "$SIGNALS" 2>/dev/null | tail -1)
printf '%s' "$line" | grep -q 'sess-fixture' && pass "correction signal carries author session id" || fail "correction signal carries author session id (got: $line)"
rm -f "$SIGNALS"
echo '{"prompt":"no, undo that"}' | "$SANDBOX/.claude/hooks/prompt-signal.sh"
line=$(grep '^correction:' "$SIGNALS" 2>/dev/null | tail -1)
printf '%s' "$line" | grep -q -- ':-$' && pass "missing session id -> '-' placeholder" || fail "missing session id -> '-' placeholder (got: $line)"
rm -f "$SIGNALS"
long=$(printf 'wrong %.0s' $(seq 1 40))
echo "{\"prompt\":\"$long\"}" | "$SANDBOX/.claude/hooks/prompt-signal.sh"
line=$(grep '^correction:' "$SIGNALS" 2>/dev/null | tail -1)
[ -n "$line" ] && [ "${#line}" -le 130 ] && pass "excerpt truncated to a bounded line" || fail "excerpt truncated to a bounded line (len ${#line})"
[ "$(wc -l < "$SIGNALS")" -eq 1 ] && pass "multiline-safe: one signal = one line" || fail "multiline-safe: one signal = one line"

echo "== stop-reflect-nudge.sh =="
out=$(echo '{"session_id":"t1"}' | "$SANDBOX/.claude/hooks/stop-reflect-nudge.sh")
echo "$out" | jq -e '.decision == "block"' >/dev/null 2>&1 && pass "signals present -> block" || fail "signals present -> block (got: $out)"
[ -f "$SANDBOX/.claude/memory/.nudged-t1" ] && pass "nudge marker created" || fail "nudge marker created"
out=$(echo '{"session_id":"t1"}' | "$SANDBOX/.claude/hooks/stop-reflect-nudge.sh")
[ -z "$out" ] && pass "second stop same session -> silent (loop guard)" || fail "second stop same session -> silent (got: $out)"
rm -f "$SIGNALS" "$SANDBOX/.claude/memory/.nudged-t1"
out=$(echo '{"session_id":"t2"}' | "$SANDBOX/.claude/hooks/stop-reflect-nudge.sh")
[ -z "$out" ] && [ ! -f "$SANDBOX/.claude/memory/.nudged-t2" ] && pass "clean session -> silent, no marker" || fail "clean session -> silent, no marker"

echo "== post-edit-verify.sh =="
echo '{"tool_input":{"file_path":"'"$SANDBOX"'/src/app.py"}}' | "$SANDBOX/.claude/hooks/post-edit-verify.sh"
[ $? -eq 0 ] && pass "passing verify -> exit 0" || fail "passing verify -> exit 0"
printf '#!/usr/bin/env bash\n[ "$1" = quick ] && { echo "lint error: undefined name"; exit 1; }\nexit 0\n' > "$SANDBOX/scripts/verify.sh"
err=$(echo '{"tool_input":{"file_path":"'"$SANDBOX"'/src/app.py"}}' | "$SANDBOX/.claude/hooks/post-edit-verify.sh" 2>&1 >/dev/null)
rc=$?
[ $rc -eq 2 ] && pass "failing verify -> exit 2" || fail "failing verify -> exit 2 (got $rc)"
echo "$err" | grep -q "lint error" && pass "failure output reaches stderr" || fail "failure output reaches stderr"
grep -q '^verify-fail:' "$SIGNALS" 2>/dev/null && pass "failure logs a signal" || fail "failure logs a signal"
echo '{"session_id":"sess-fixture","tool_input":{"file_path":"'"$SANDBOX"'/src/app.py"}}' | "$SANDBOX/.claude/hooks/post-edit-verify.sh" 2>/dev/null
grep '^verify-fail:' "$SIGNALS" 2>/dev/null | tail -1 | grep -q 'sess-fixture' && pass "verify-fail signal carries author session id" || fail "verify-fail signal carries author session id"
echo '{"tool_input":{"file_path":"'"$SANDBOX"'/.claude/memory/LEARNINGS.md"}}' | "$SANDBOX/.claude/hooks/post-edit-verify.sh"
[ $? -eq 0 ] && pass "memory files exempt from the loop" || fail "memory files exempt from the loop"
rm -f "$SIGNALS"

echo "== verify.sh dispatcher (template contract) =="
# Runs the REAL repo dispatcher (the sandbox copy is a stub). Asserts only
# what survives /bootstrap: the *.sh/*.json arms, the usage exit, and the
# sentinel markers. Never runs `full` here (recursion) or the *) fallback
# (bootstrap replaces it).
mkdir -p "$SANDBOX/fixtures"
printf '#!/usr/bin/env bash\nexit 0\n' > "$SANDBOX/fixtures/good.sh"
printf '#!/usr/bin/env bash\nif true; then\n' > "$SANDBOX/fixtures/bad.sh"
printf '{ "unterminated":\n' > "$SANDBOX/fixtures/bad.json"
"$ROOT/scripts/verify.sh" quick "$SANDBOX/fixtures/good.sh" >/dev/null 2>&1 && pass "quick: valid .sh -> exit 0" || fail "quick: valid .sh -> exit 0"
"$ROOT/scripts/verify.sh" quick "$SANDBOX/fixtures/bad.sh" >/dev/null 2>&1 && fail "quick: broken .sh -> nonzero" || pass "quick: broken .sh -> nonzero"
"$ROOT/scripts/verify.sh" quick "$SANDBOX/fixtures/bad.json" >/dev/null 2>&1 && fail "quick: broken .json -> nonzero" || pass "quick: broken .json -> nonzero"
"$ROOT/scripts/verify.sh" bogus >/dev/null 2>&1
rc=$?
[ "$rc" -eq 64 ] && pass "unknown mode -> exit 64" || fail "unknown mode -> exit 64 (got $rc)"
for m in quick:start quick:end full:start full:end; do
  grep -q "janus:bootstrap:$m" "$ROOT/scripts/verify.sh" && pass "sentinel janus:bootstrap:$m present" || fail "sentinel janus:bootstrap:$m present"
done

echo "== merge-gate.sh (which PRs merge without the operator) =="
mg() { printf '%s' "$1" | "$ROOT/scripts/merge-gate.sh" "${2:-abc}" main 2>&1; }
OKPR='{"state":"OPEN","isCrossRepository":false,"isDraft":false,"baseRefName":"main","headRefOid":"abc","labels":[{"name":"docs"}],"changedFiles":3,"files":[{"path":"docs/USAGE.md"},{"path":"scripts/verify.sh"},{"path":".claude/skills/reflect/SKILL.md"}]}'
withj() { printf '%s' "$OKPR" | jq -c "$1"; }
out=$(mg "$OKPR"); rc=$?
[ "$rc" -eq 0 ] && [ "$out" = "MERGE" ] && pass "merge-gate: ordinary green PR -> MERGE" || fail "merge-gate: ordinary green PR -> MERGE (rc $rc, got: $out)"
check_hold() {
  local label=$1 json=$2 want=$3 sha=${4:-abc} out rc
  out=$(mg "$json" "$sha"); rc=$?
  { [ "$rc" -eq 1 ] && echo "$out" | grep -qF "$want"; } && pass "merge-gate: $label -> HOLD" || fail "merge-gate: $label -> HOLD '$want' (rc $rc, got: $out)"
}
check_hold "draft" "$(withj '.isDraft=true')" "draft"
check_hold "fork" "$(withj '.isCrossRepository=true')" "this repository"
check_hold "other base branch" "$(withj '.baseRefName="release"')" "does not target main"
check_hold "closed PR" "$(withj '.state="MERGED"')" "not open"
check_hold "head moved" "$OKPR" "head moved" "def"
for l in hold do-not-merge question: loop:hold Hold " HOLD "; do
  check_hold "label '$l'" "$(printf '%s' "$OKPR" | jq -c --arg l "$l" '.labels=[{"name":$l}]')" "label"
done
for f in .github/workflows/verify.yml .github/CODEOWNERS .claude/settings.json .claude/settings.local.json .claude/hooks/session-start.sh scripts/merge-gate.sh .Claude/settings.json .GITHUB/x.yml; do
  check_hold "change to $f" "$(printf '%s' "$OKPR" | jq -c --arg f "$f" '.files+=[{"path":$f}] | .changedFiles=4')" "$f"
done
check_hold "truncated file list" "$(withj '.changedFiles=150')" "incomplete"
check_hold "no files" "$(withj '.files=[] | .changedFiles=0')" "no files"
# Malformed shapes must hold, never read as "nothing to object to".
for bad in 'del(.files)' '.files=null' '.files+=[{"path":null}]' '.files=[".github/x"]' '.files+=[{"path":7}]' \
           'del(.labels)' '.labels=null' '.labels=["hold"]' '.labels={"hold":1}' 'del(.state)' '.changedFiles="3"' '.changedFiles=2.5' 'del(.baseRefName)'; do
  check_hold "malformed: $bad" "$(withj "$bad")" "unreadable"
done
out=$(printf 'not json' | "$ROOT/scripts/merge-gate.sh" abc main 2>/dev/null); rc=$?
[ "$rc" -eq 2 ] && pass "merge-gate: non-JSON input -> exit 2" || fail "merge-gate: non-JSON input -> exit 2 (got $rc)"
"$ROOT/scripts/merge-gate.sh" abc </dev/null >/dev/null 2>&1; rc=$?
[ "$rc" -eq 2 ] && pass "merge-gate: missing base arg -> exit 2" || fail "merge-gate: missing base arg -> exit 2 (got $rc)"
wf="$ROOT/.github/workflows/merge-when-green.yml"
grep -q 'workflows: \[verify\]' "$wf" && pass "merge-when-green.yml runs after verify" || fail "merge-when-green.yml must trigger on the verify workflow_run"
grep -q "conclusion == 'success'" "$wf" && pass "merge-when-green.yml acts only on a passing run" || fail "merge-when-green.yml must require a successful verify run"
grep -q 'head_repository.full_name == github.repository' "$wf" && pass "merge-when-green.yml ignores runs from forks" || fail "merge-when-green.yml must ignore fork runs"
grep -q -- '--match-head-commit "\$HEAD_SHA"' "$wf" && pass "merge-when-green.yml merges only the verified commit" || fail "merge-when-green.yml must pass --match-head-commit"
grep -q 'gh workflow run verify.yml' "$wf" && grep -q 'workflow_dispatch:' "$ROOT/.github/workflows/verify.yml" && pass "a merge re-runs verify on the base branch" || fail "merge-when-green must dispatch verify on the base branch after merging"
grep -q "workflow_run.event == 'workflow_dispatch'" "$wf" && pass "merge-when-green.yml accepts dispatched verify runs" || fail "merge-when-green.yml must accept verify runs started by dispatch (sync-baseline opens PRs whose pull_request runs wait for approval)"
sw="$ROOT/.github/workflows/sync-baseline.yml"
grep -q 'if \[ ! -f .janus-baseline \]' "$sw" && pass "sync-baseline.yml runs only in opted-in repos" || fail "sync-baseline.yml must skip repos without .janus-baseline"
if grep -nE "^[[:space:]]*if:.*hashFiles" "$ROOT"/.github/workflows/*.yml >/dev/null; then fail "a job-level if: calls hashFiles(), which GitHub does not allow there"; else pass "no job-level if: calls hashFiles()"; fi
if command -v actionlint >/dev/null 2>&1; then
  if al=$(actionlint "$ROOT"/.github/workflows/*.yml 2>&1); then pass "actionlint: workflows clean"; else fail "actionlint: $al"; fi
else
  echo "  skip: actionlint unavailable — workflow lint skipped (CI installs it)"
fi
grep -q 'gh workflow run verify.yml --repo "\$REPO" --ref "\$branch"' "$sw" && pass "sync-baseline.yml dispatches verify on its branch" || fail "sync-baseline.yml must dispatch verify on the sync branch"
grep -q "grep -qE '\^\[A-Za-z0-9._-\]+/\[A-Za-z0-9._-\]+\$'" "$sw" && grep -q "grep -E '\^baseline-v\[0-9\]+\$'" "$sw" && pass "sync-baseline.yml validates the upstream name and tag" || fail "sync-baseline.yml must validate the upstream and tag names"
grep -q 'if \[ ! -f baseline.txt \] || \[ -f .janus-baseline \]' "$ROOT/.github/workflows/release-baseline.yml" 2>/dev/null \
  && pass "release-baseline.yml tags nothing in a repo that syncs from an upstream" || { [ -f "$ROOT/.janus-baseline" ] && [ ! -f "$ROOT/.github/workflows/release-baseline.yml" ] && pass "no release-baseline.yml here (a child)"; } || fail "release-baseline.yml must exit early in a repo with .janus-baseline"
grep -q '^name: verify$' "$ROOT/.github/workflows/verify.yml" && pass "verify workflow keeps the name merge-when-green waits on" || fail "verify.yml must stay named 'verify'"

echo "== sync-baseline.sh (template updates into a child) =="
SB="$SANDBOX/sync"
mk_up() {  # mk_up <dir> <file-content-suffix>: an upstream checkout with two baseline files
  rm -rf "$1"; mkdir -p "$1/scripts" "$1/docs"
  printf 'scripts/a.sh\ndocs/b.md\n' > "$1/baseline.txt"
  printf '#!/usr/bin/env bash\necho a%s\n' "$2" > "$1/scripts/a.sh"; chmod +x "$1/scripts/a.sh"
  printf 'b%s\n' "$2" > "$1/docs/b.md"
}
mk_child() {
  rm -rf "$SB/child"; mkdir -p "$SB/child/scripts"
  cp "$ROOT/scripts/sync-baseline.sh" "$SB/child/scripts/"
  printf 'upstream example/janus\n' > "$SB/child/.janus-baseline"
}
runsync() { (cd "$SB/child" && ./scripts/sync-baseline.sh "$1" "$2" 2>&1); }
mkdir -p "$SB"
mk_up "$SB/v1" 1; mk_up "$SB/v2" 2
# First adoption: everything written, exit 4, lock filled.
mk_child; printf 'local\n' > "$SB/child/docs-b-placeholder"
out=$(runsync "$SB/v1" baseline-v1); rc=$?
[ "$rc" -eq 4 ] && grep -q '^version baseline-v1$' "$SB/child/.janus-baseline" && [ "$(grep -c '^sha256 ' "$SB/child/.janus-baseline")" = 2 ] \
  && pass "sync: first adoption writes every file, fills the lock, exit 4" || fail "sync: first adoption (rc $rc, out: $out)"
[ -x "$SB/child/scripts/a.sh" ] && pass "sync: executable bit carried" || fail "sync: executable bit carried"
out=$(runsync "$SB/v1" baseline-v1); rc=$?
[ "$rc" -eq 3 ] && [ -z "$out" ] && pass "sync: same version -> exit 3, nothing done" || fail "sync: same version (rc $rc, out: $out)"
# Untouched files update cleanly.
out=$(runsync "$SB/v2" baseline-v2); rc=$?
[ "$rc" -eq 0 ] && grep -q b2 "$SB/child/docs/b.md" && echo "$out" | grep -q '^update docs/b.md$' \
  && pass "sync: untouched files update, exit 0" || fail "sync: untouched update (rc $rc, out: $out)"
# A locally edited file is kept and reported; the rest still updates.
mk_child; runsync "$SB/v1" baseline-v1 >/dev/null
printf 'edited here\n' > "$SB/child/docs/b.md"
out=$(runsync "$SB/v2" baseline-v2); rc=$?
[ "$rc" -eq 1 ] && grep -q 'edited here' "$SB/child/docs/b.md" && grep -q a2 "$SB/child/scripts/a.sh" && echo "$out" | grep -q '^kept-local docs/b.md$' \
  && pass "sync: local edit kept, others updated, exit 1" || fail "sync: local edit kept (rc $rc, out: $out)"
mk_up "$SB/v3" 3
out=$(runsync "$SB/v3" baseline-v3); rc=$?
[ "$rc" -eq 1 ] && grep -q 'edited here' "$SB/child/docs/b.md" && pass "sync: a kept-local file stays kept on the next release" || fail "sync: kept-local persists (rc $rc, out: $out)"
# A file the baseline drops is removed when untouched.
mk_child; runsync "$SB/v1" baseline-v1 >/dev/null
mk_up "$SB/v4" 4; printf 'scripts/a.sh\n' > "$SB/v4/baseline.txt"
out=$(runsync "$SB/v4" baseline-v4); rc=$?
[ "$rc" -eq 1 ] && [ ! -e "$SB/child/docs/b.md" ] && ! grep -q 'docs/b.md' "$SB/child/.janus-baseline" \
  && pass "sync: dropped untouched file removed and unlocked, exit 1 for review" || fail "sync: dropped file removed (rc $rc, out: $out)"
# Unsafe manifests and missing opt-in refuse.
for badp in '../evil' '/etc/passwd' 'CLAUDE.md' '.github/workflows/x.yml'; do
  mk_up "$SB/bad" 9; printf '%s\n' "$badp" > "$SB/bad/baseline.txt"
  mk_child; out=$(runsync "$SB/bad" baseline-v9); rc=$?
  [ "$rc" -eq 2 ] && pass "sync: refuses manifest path $badp" || fail "sync: refuses $badp (rc $rc, out: $out)"
done
mk_child; rm -f "$SB/child/.janus-baseline"
out=$(runsync "$SB/v1" baseline-v1); rc=$?
[ "$rc" -eq 2 ] && echo "$out" | grep -q 'not opted in' && pass "sync: no lock -> exit 2 (not opted in)" || fail "sync: no lock (rc $rc, out: $out)"
# The real manifest names only files that exist and paths the script accepts.
bl_bad=""
[ -f "$ROOT/baseline.txt" ] && while IFS= read -r p; do
  case "$p" in .claude/*|scripts/*|docs/*) [ -f "$ROOT/$p" ] || bl_bad="$bl_bad $p" ;; *) bl_bad="$bl_bad $p" ;; esac
done < <(grep -vE '^[[:space:]]*(#|$)' "$ROOT/baseline.txt")
[ -f "$ROOT/baseline.txt" ] || pass "no baseline.txt here (a child): manifest check skipped"
[ -z "$bl_bad" ] && pass "baseline.txt lists only existing, syncable files" || fail "baseline.txt bad entries:$bl_bad"
# The script is itself a baseline file: replacing it mid-run must not break the run.
mk_up "$SB/s1" 1; printf 'scripts/a.sh\nscripts/sync-baseline.sh\n' > "$SB/s1/baseline.txt"; cp "$ROOT/scripts/sync-baseline.sh" "$SB/s1/scripts/"
mk_child; runsync "$SB/s1" baseline-v1 >/dev/null
cp -r "$SB/s1" "$SB/s2"; { head -1 "$ROOT/scripts/sync-baseline.sh"; printf '# %.0s' $(seq 1 400); echo; tail -n +2 "$ROOT/scripts/sync-baseline.sh"; } > "$SB/s2/scripts/sync-baseline.sh"; chmod +x "$SB/s2/scripts/sync-baseline.sh"
out=$(runsync "$SB/s2" baseline-v2); rc=$?
[ "$rc" -eq 0 ] && grep -q '^version baseline-v2$' "$SB/child/.janus-baseline" && pass "sync: replacing its own script mid-run still finishes and writes the lock" || fail "sync: self-update (rc $rc, out: $out)"
# A kept-local file with no lock entry, listed last, must not stop the lock rewrite.
mk_child; runsync "$SB/v1" baseline-v1 >/dev/null
cp -r "$SB/v2" "$SB/v2z"; printf 'scripts/a.sh\ndocs/b.md\nscripts/z.sh\n' > "$SB/v2z/baseline.txt"; echo up > "$SB/v2z/scripts/z.sh"; echo mine > "$SB/child/scripts/z.sh"
out=$(runsync "$SB/v2z" baseline-v2); rc=$?
[ "$rc" -eq 1 ] && grep -q '^version baseline-v2$' "$SB/child/.janus-baseline" && [ ! -e "$SB/child/.janus-baseline.tmp" ] && grep -q mine "$SB/child/scripts/z.sh" \
  && pass "sync: trailing kept-local file still rewrites the lock, no .tmp left" || fail "sync: trailing kept-local (rc $rc, out: $out)"
# Duplicate manifest lines are collapsed, not written twice into the lock.
mk_child; cp -r "$SB/v1" "$SB/vd"; printf 'scripts/a.sh\ndocs/b.md\ndocs/b.md\n' > "$SB/vd/baseline.txt"
runsync "$SB/vd" baseline-v1 >/dev/null
[ "$(grep -c ' docs/b.md$' "$SB/child/.janus-baseline")" = 1 ] && pass "sync: duplicate manifest line written once" || fail "sync: duplicate manifest line"
# Symlinks: never follow one out of either tree.
SECRET="$SB/secret.txt"; echo SECRET > "$SECRET"
mk_up "$SB/vl" 1; ln -sf "$SECRET" "$SB/vl/docs/b.md"
mk_child; out=$(runsync "$SB/vl" baseline-v1); rc=$?
[ "$rc" -eq 2 ] && ! grep -rq SECRET "$SB/child" && pass "sync: refuses an upstream file that is a symlink" || fail "sync: upstream symlink (rc $rc, out: $out)"
mk_up "$SB/vl2" 1; mv "$SB/vl2/docs" "$SB/outdir"; ln -s "$SB/outdir" "$SB/vl2/docs"
mk_child; out=$(runsync "$SB/vl2" baseline-v1); rc=$?
[ "$rc" -eq 2 ] && pass "sync: refuses an upstream directory that is a symlink" || fail "sync: upstream dir symlink (rc $rc, out: $out)"
mk_child; mkdir -p "$SB/child/docs"; echo keep > "$SB/target.md"; ln -s "$SB/target.md" "$SB/child/docs/b.md"
out=$(runsync "$SB/v1" baseline-v1); rc=$?
[ "$rc" -eq 2 ] && grep -q keep "$SB/target.md" && pass "sync: never writes through a local symlink" || fail "sync: local symlink (rc $rc, out: $out)"
# The lock is input too: a bad path or line refuses before anything is removed.
for line in "sha256 $(printf 'a%.0s' $(seq 64)) ../victim.txt" "sha256 $(printf 'a%.0s' $(seq 64)) CLAUDE.md" "sha256 nothex docs/b.md" "garbage line"; do
  mk_child; echo victim > "$SB/victim.txt"; echo mine > "$SB/child/CLAUDE.md"
  printf '%s\n' "$line" >> "$SB/child/.janus-baseline"
  out=$(runsync "$SB/v1" baseline-v1); rc=$?
  [ "$rc" -eq 2 ] && [ -f "$SB/victim.txt" ] && [ -f "$SB/child/CLAUDE.md" ] && pass "sync: refuses lock line '${line:0:24}…'" || fail "sync: lock line '$line' (rc $rc, out: $out)"
done
for badp in 'docs/a b.md'; do
  mk_up "$SB/bad" 9; printf '%s\n' "$badp" > "$SB/bad/baseline.txt"
  mk_child; out=$(runsync "$SB/bad" baseline-v9); rc=$?
  [ "$rc" -eq 2 ] && pass "sync: refuses manifest path with whitespace" || fail "sync: whitespace path (rc $rc, out: $out)"
done
# A tampered lock naming an in-root file outside the baseline: removal is held for review.
mk_child; runsync "$SB/v1" baseline-v1 >/dev/null; mkdir -p "$SB/child/docs"; echo mine > "$SB/child/docs/DECISIONS.md"
printf 'sha256 %s docs/DECISIONS.md\n' "$(sha256sum "$SB/child/docs/DECISIONS.md" | cut -d' ' -f1)" >> "$SB/child/.janus-baseline"
out=$(runsync "$SB/v2" baseline-v2); rc=$?
[ "$rc" -eq 1 ] && echo "$out" | grep -q '^remove docs/DECISIONS.md$' && pass "sync: any removal exits 1 so the PR holds" || fail "sync: removal held (rc $rc, out: $out)"
# A glob in a lock line is a literal, never expanded against the tree.
mk_child; runsync "$SB/v1" baseline-v1 >/dev/null; printf 'sha256 %s docs/*.md\n' "$(printf 'a%.0s' $(seq 64))" >> "$SB/child/.janus-baseline"
out=$(runsync "$SB/v2" baseline-v2); rc=$?
grep -q 'docs/\*\.md' "$SB/child/.janus-baseline" && fail "sync: glob lock line kept verbatim in the new lock" || pass "sync: glob in a lock line is not expanded (b.md still synced: $(grep -c ' docs/b.md$' "$SB/child/.janus-baseline"))"
# A preset SYNC_BASELINE_ROOT must not make the script delete itself.
mk_child; SYNC_BASELINE_ROOT="$SB/child" SYNC_BASELINE_SELF="" bash -c 'cd "$1" && ./scripts/sync-baseline.sh "$2" baseline-v1 >/dev/null 2>&1' _ "$SB/child" "$SB/v1"
[ -f "$SB/child/scripts/sync-baseline.sh" ] && pass "sync: preset environment does not delete the real script" || fail "sync: script deleted itself under a preset environment"
grep -q "isCrossRepository | not" "$ROOT/.github/workflows/sync-baseline.yml" && pass "sync-baseline.yml ignores fork PRs when checking for an earlier proposal" || fail "sync-baseline.yml must not count fork PRs"
# A generator change regenerates AGENTS.md in the same sync, so the child's drift check stays green.
mk_child; runsync "$SB/v1" baseline-v1 >/dev/null
cp "$ROOT/scripts/generate-agents-md.sh" "$SB/child/scripts/"; printf '# Child\n\n- fact\n' > "$SB/child/CLAUDE.md"
(cd "$SB/child" && ./scripts/generate-agents-md.sh >/dev/null 2>&1)
sed -i 's/Not Claude Code?/Not Claude Code (old)?/' "$SB/child/AGENTS.md"
out=$(runsync "$SB/v2" baseline-v2); rc=$?
echo "$out" | grep -q '^update AGENTS.md (regenerated)$' && (cd "$SB/child" && ./scripts/generate-agents-md.sh --check >/dev/null 2>&1) \
  && pass "sync: regenerates a drifted AGENTS.md" || fail "sync: AGENTS.md regeneration (rc $rc, out: $out)"
grep -q "state=\$(gh pr view" "$ROOT/.github/workflows/merge-when-green.yml" && grep -q '"\$state" != "MERGED"' "$ROOT/.github/workflows/merge-when-green.yml" \
  && pass "merge-when-green.yml confirms MERGED before reporting a merge" || fail "merge-when-green.yml must read the PR state back after merging"
# A CRLF lock still reads.
mk_child; runsync "$SB/v1" baseline-v1 >/dev/null; sed -i 's/$/\r/' "$SB/child/.janus-baseline"
out=$(runsync "$SB/v2" baseline-v2); rc=$?
[ "$rc" -eq 0 ] && grep -q b2 "$SB/child/docs/b.md" && pass "sync: CRLF lock read correctly" || fail "sync: CRLF lock (rc $rc, out: $out)"
rm -rf "$SB"

echo "== check-loops.sh (loop manifest) =="
"$ROOT/scripts/check-loops.sh" >/dev/null 2>&1 && pass "repo manifest validates (exit 0)" || fail "repo manifest validates (exit 0)"
printf 'loops:\n  - name: broken\n    driver: routine\n' > "$SANDBOX/loops-broken.yaml"
"$ROOT/scripts/check-loops.sh" "$SANDBOX/loops-broken.yaml" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && pass "incomplete loop entry -> exit 2" || fail "incomplete loop entry -> exit 2 (got $rc)"
err=$("$ROOT/scripts/check-loops.sh" "$SANDBOX/loops-broken.yaml" 2>&1 >/dev/null)
echo "$err" | grep -q "missing schedule" && pass "schema violation names the missing key" || fail "schema violation names the missing key (got: $err)"
"$ROOT/scripts/check-loops.sh" "$SANDBOX/no-such-loops.yaml" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 1 ] && pass "missing manifest -> exit 1" || fail "missing manifest -> exit 1 (got $rc)"
printf 'loops:\n  - name: ghost\n    schedule: "17 1 * * *"\n    driver: github-action\n    workflow: no-such.yml\n    enabled: true\n    owner: fixture\n' > "$SANDBOX/loops-ghost.yaml"
"$ROOT/scripts/check-loops.sh" "$SANDBOX/loops-ghost.yaml" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && pass "ghost workflow reference -> exit 2" || fail "ghost workflow reference -> exit 2 (got $rc)"

echo "== check-ledger-aging.sh (Evidence-1 staleness nudge) =="
LFIX="$SANDBOX/ledger-aging.md"
stale_date=$(date -u -d '-40 days' +%Y-%m-%d 2>/dev/null)
fresh_date=$(date -u +%Y-%m-%d)
old_promoted_date=$(date -u -d '-90 days' +%Y-%m-%d 2>/dev/null)
if [ -z "$stale_date" ] || [ -z "$old_promoted_date" ]; then
  echo "  skip: date -d unavailable — check-ledger-aging.sh fixtures skipped"
else
  cat > "$LFIX" <<EOF
# fixture ledger

<!-- entries below this line -->

## L-100 · $stale_date · Stale Evidence-1 candidate
- Trigger: fixture
- Rule: fixture rule
- Scope: project
- Evidence: 1
- Status: candidate

## L-101 · $fresh_date · Fresh Evidence-1 candidate
- Trigger: fixture
- Rule: fixture rule
- Scope: project
- Evidence: 1
- Status: candidate

## L-102 · $old_promoted_date · Stale but already promoted
- Trigger: fixture
- Rule: fixture rule
- Scope: project
- Evidence: 1
- Status: promoted:CLAUDE.md (Evidence 1 — promoted on explicit user confirmation)

## L-103 · $old_promoted_date · Stale but ripe (Evidence 2, own review path already)
- Trigger: fixture
- Rule: fixture rule
- Scope: project
- Evidence: 2
- Status: candidate
EOF
  out=$("$ROOT/scripts/check-ledger-aging.sh" "$LFIX" 30)
  rc=$?
  [ "$rc" -eq 0 ] && pass "check-ledger-aging: always exits 0 (nudge, not a gate)" || fail "check-ledger-aging: always exits 0 (got $rc)"
  echo "$out" | grep -q "L-100" && pass "stale Evidence-1 candidate flagged" || fail "stale Evidence-1 candidate flagged (got: $out)"
  echo "$out" | grep -q "L-101" && fail "fresh candidate must not be flagged (got: $out)" || pass "fresh candidate must not be flagged"
  echo "$out" | grep -q "L-102" && fail "already-promoted entry must not be flagged (got: $out)" || pass "already-promoted entry must not be flagged"
  echo "$out" | grep -q "L-103" && fail "Evidence>=2 entry must not be flagged (ripe path covers it) (got: $out)" || pass "Evidence>=2 entry must not be flagged"
  echo "$out" | grep -q "^check-ledger-aging: 1 candidate" && pass "aging count is exactly 1" || fail "aging count is exactly 1 (got: $out)"
fi
out=$("$ROOT/scripts/check-ledger-aging.sh" "$SANDBOX/no-such-ledger.md" 2>&1)
rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && pass "missing ledger -> silent exit 0" || fail "missing ledger -> silent exit 0 (got rc=$rc, out=$out)"
out=$("$ROOT/scripts/check-ledger-aging.sh" "$ROOT/.claude/memory/LEARNINGS.md" 999999)
rc=$?
[ "$rc" -eq 0 ] && [ -z "$out" ] && pass "real ledger, huge threshold -> silent exit 0" || fail "real ledger, huge threshold -> silent exit 0 (got rc=$rc, out=$out)"
echo "== generate-agents-md.sh (AGENTS.md mirror, #22) =="
"$ROOT/scripts/generate-agents-md.sh" --check >/dev/null 2>&1
rc=$?
[ "$rc" -eq 0 ] && pass "real AGENTS.md matches CLAUDE.md (exit 0)" || fail "real AGENTS.md matches CLAUDE.md (got $rc)"
AGENTSFIX="$SANDBOX/agents-fixture"
mkdir -p "$AGENTSFIX"
printf '# Fixture project\n\n- a fact\n' > "$AGENTSFIX/CLAUDE.src.md"
"$ROOT/scripts/generate-agents-md.sh" "$AGENTSFIX/CLAUDE.src.md" "$AGENTSFIX/AGENTS.out.md" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 0 ] && pass "generation exits 0" || fail "generation exits 0 (got $rc)"
grep -q "a fact" "$AGENTSFIX/AGENTS.out.md" 2>/dev/null && pass "generated file carries source content" || fail "generated file carries source content"
grep -q "GENERATED FILE" "$AGENTSFIX/AGENTS.out.md" 2>/dev/null && pass "generated file carries a do-not-edit header" || fail "generated file carries a do-not-edit header"
grep -q 'Not Claude Code?' "$AGENTSFIX/AGENTS.out.md" 2>/dev/null && pass "generated file tells other agents to run verify by hand" || fail "generated file lacks the note for agents other than Claude Code"
"$ROOT/scripts/generate-agents-md.sh" --check "$AGENTSFIX/CLAUDE.src.md" "$AGENTSFIX/AGENTS.out.md" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 0 ] && pass "--check: in-sync pair -> exit 0" || fail "--check: in-sync pair -> exit 0 (got $rc)"
printf '# Fixture project\n\n- a fact\n- hand-edited drift\n' > "$AGENTSFIX/AGENTS.out.md"
"$ROOT/scripts/generate-agents-md.sh" --check "$AGENTSFIX/CLAUDE.src.md" "$AGENTSFIX/AGENTS.out.md" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && pass "--check: drifted pair -> exit 2" || fail "--check: drifted pair -> exit 2 (got $rc)"
"$ROOT/scripts/generate-agents-md.sh" --check "$AGENTSFIX/no-such-src.md" "$AGENTSFIX/AGENTS.out.md" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 1 ] && pass "missing source -> exit 1" || fail "missing source -> exit 1 (got $rc)"
"$ROOT/scripts/generate-agents-md.sh" --check "$AGENTSFIX/CLAUDE.src.md" "$AGENTSFIX/no-such-out.md" >/dev/null 2>&1
rc=$?
[ "$rc" -eq 2 ] && pass "missing OUT under --check -> exit 2 (fails closed, not a silent pass)" || fail "missing OUT under --check -> exit 2 (got $rc)"

echo "== gh stub (session-start work line) =="
# Answers the gh shapes the session-start work line asks for; everything
# else degrades to [].
mkdir -p "$SANDBOX/bin"
cat > "$SANDBOX/bin/gh" <<'EOF'
#!/usr/bin/env bash
args="$*"
case "$args" in
  *"pr list"*) echo '[{"number":7,"title":"stub PR","createdAt":"2026-08-10T00:00:00Z","updatedAt":"2026-08-10T00:00:00Z","headRefName":"claude/stub-branch"}]' ;;
  *"issue list"*"task:"*) echo '[{"number":3,"createdAt":"2026-08-01T00:00:00Z"}]' ;;
  *"issue list"*"question:"*) echo '[{"number":4,"title":"stub question","createdAt":"2026-08-12T00:00:00Z","updatedAt":"2026-08-12T00:00:00Z"}]' ;;
  *"pr checks"*) printf 'test\tpass\t1m\thttps://example.invalid\n' ;;
  *"pr view"*|*"issue view"*) echo '{"comments":[]}' ;;
  *"repo view"*) echo 'stub' ;;
  *) echo '[]' ;;
esac
EOF
chmod +x "$SANDBOX/bin/gh"

echo "== ledger and decision ids are unique (append-only union-merge guard) =="
# .gitattributes union-merges these files so parallel branches stop
# conflicting on them; the trade is that two branches can both land an entry
# under the same id. That must fail loudly here rather than merge silently.
dupe_ids() { grep -oE "^## $2[A-Za-z0-9-]+" "$1" 2>/dev/null | sort | uniq -d; }
d=$(dupe_ids "$ROOT/docs/DECISIONS.md" "DL-")
[ -z "$d" ] && pass "docs/DECISIONS.md has no duplicate lock id" || fail "docs/DECISIONS.md has duplicate lock id(s): $d"
# The id is read whole, slug included. Read as digits only, entries minted on
# one day all matched `## L-<date>` and failed this check, which made the
# date-plus-slug id unusable for more than one entry a day (found in
# child-f, which carried the fix; overlord carries it too).
d=$(grep -oE '^## L-[A-Za-z0-9-]+' "$ROOT/.claude/memory/LEARNINGS.md" 2>/dev/null | sort | uniq -d)
[ -z "$d" ] && pass "LEARNINGS.md has no duplicate learning id" || fail "LEARNINGS.md has duplicate learning id(s): $d"
# Red-first proof the check can actually fail: a fixture file with a known dupe.
printf '## DL-2026-01-01-a · x\n## DL-2026-01-01-a · y\n' > "$SANDBOX/dupe-fixture.md"
d=$(dupe_ids "$SANDBOX/dupe-fixture.md" "DL-")
[ -n "$d" ] && pass "duplicate-id check detects a planted duplicate" || fail "duplicate-id check detects a planted duplicate"
printf '## L-20260101-alpha-one · x\n## L-20260101-beta-two · y\n' > "$SANDBOX/slug-fixture.md"
d=$(grep -oE '^## L-[A-Za-z0-9-]+' "$SANDBOX/slug-fixture.md" | sort | uniq -d)
[ -z "$d" ] && pass "two date+slug ids from one day are not duplicates" || fail "two date+slug ids from one day read as duplicates: $d"

echo "== session-start.sh: work line (backlog visibility) =="
# Renders only when gh + jq + a github.com origin all hold; every failure
# path is silent. A gh that errors covers the no-gh guard behaviorally —
# absence itself cannot be fixtured (PATH always carries the stub's dir).
WORKD="$SANDBOX/workline"
git init -q -b main "$WORKD" 2>/dev/null || git init -q "$WORKD"
git -C "$WORKD" remote add origin https://github.com/example/child.git
mkdir -p "$WORKD/.claude/memory"
printf '# Sandbox project\n\n- App stack: wired (fixture)\n' > "$WORKD/CLAUDE.md"
date +%s > "$WORKD/.claude/memory/recalibrated-at"
out=$(echo '{"source":"startup"}' | CLAUDE_PROJECT_DIR="$WORKD" PATH="$SANDBOX/bin:$PATH" "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "work: 1 task:, 1 question:" && pass "gh available -> work line renders counts" || fail "gh available -> work line renders counts (got: $out)"
echo "$out" | grep -q "1 open PRs" && pass "work line carries open-PR count" || fail "work line carries open-PR count (got: $out)"
mkdir -p "$SANDBOX/badbin"
printf '#!/usr/bin/env bash\nexit 1\n' > "$SANDBOX/badbin/gh"
chmod +x "$SANDBOX/badbin/gh"
out=$(echo '{"source":"startup"}' | CLAUDE_PROJECT_DIR="$WORKD" PATH="$SANDBOX/badbin:$PATH" "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "work:" && fail "failing gh -> silent (got: $out)" || pass "failing gh -> silent"
rm -rf "$WORKD"

echo "== session-start.sh =="
# Seed controlled CLAUDE.md state (L-009): these fixtures must pass in bootstrapped
# children too, so never depend on the live repo's facts block.
printf '# Sandbox project\n\n- App stack: NOT BOOTSTRAPPED — run /bootstrap.\n' > "$SANDBOX/CLAUDE.md"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "bootstrap" && pass "un-bootstrapped repo -> bootstrap nudge" || fail "un-bootstrapped repo -> bootstrap nudge (got: $out)"
# Leftover signals: a session that died or skipped the Stop nudge must not lose its lessons.
printf 'correction:2026-01-01T00:00:00Z\nverify-fail:/tmp/x\n' > "$SIGNALS"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "unprocessed learning signal" && pass "leftover signals -> reflect nudge" || fail "leftover signals -> reflect nudge (got: $out)"
out=$(echo '{"source":"compact"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "unprocessed learning signal" && fail "compact -> no duplicate signals line (got: $out)" || pass "compact -> no duplicate signals line"
echo "$out" | grep -q "Learning signals pending: 2" && pass "compact line reports pending count" || fail "compact line reports pending count (got: $out)"
rm -f "$SIGNALS"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "unprocessed" && fail "no signals -> silent (got: $out)" || pass "no signals -> silent"
# Decouple ledger fixtures from the shipped ledger's real entries: truncate the
# sandbox copy to header + marker so the fixtures below control what exists.
awk '{print} /<!-- entries below this line -->/{exit}' "$SANDBOX/.claude/memory/LEARNINGS.md" > "$SANDBOX/.claude/memory/LEARNINGS.md.tmp" \
  && mv "$SANDBOX/.claude/memory/LEARNINGS.md.tmp" "$SANDBOX/.claude/memory/LEARNINGS.md"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "consider /evolve" && fail "clean ledger -> no memory line" || pass "clean ledger -> no memory line"
printf '\n## L-900 · 2026-01-01 · Fixture entry\n- Trigger: fixture\n- Rule: fixture rule\n- Scope: project\n- Evidence: 2\n- Status: candidate\n' >> "$SANDBOX/.claude/memory/LEARNINGS.md"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "1 with Evidence >= 2" && pass "ripe learning counted (spec text not miscounted)" || fail "ripe learning counted (got: $out)"
# Regression: multi-digit Evidence must count as ripe (numeric >=, not a [2-9] first-digit match).
awk '{print} /<!-- entries below this line -->/{exit}' "$SANDBOX/.claude/memory/LEARNINGS.md" > "$SANDBOX/.claude/memory/LEARNINGS.md.tmp" \
  && mv "$SANDBOX/.claude/memory/LEARNINGS.md.tmp" "$SANDBOX/.claude/memory/LEARNINGS.md"
printf '\n## L-901 · 2026-01-01 · Double-digit evidence fixture\n- Trigger: fixture\n- Rule: fixture rule\n- Scope: project\n- Evidence: 10\n- Status: candidate\n' >> "$SANDBOX/.claude/memory/LEARNINGS.md"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "1 candidate learnings, 1 with Evidence >= 2" && pass "Evidence: 10 counts as ripe" || fail "Evidence: 10 counts as ripe (got: $out)"
# Regression: a non-candidate entry's Evidence must not leak into the next entry
# (replicated children start with high-Evidence 'inherited' entries).
awk '{print} /<!-- entries below this line -->/{exit}' "$SANDBOX/.claude/memory/LEARNINGS.md" > "$SANDBOX/.claude/memory/LEARNINGS.md.tmp" \
  && mv "$SANDBOX/.claude/memory/LEARNINGS.md.tmp" "$SANDBOX/.claude/memory/LEARNINGS.md"
printf '\n## L-902 · 2026-01-01 · Inherited high-evidence fixture\n- Trigger: fixture\n- Rule: fixture rule\n- Scope: portable\n- Evidence: 3\n- Status: inherited\n\n## L-903 · 2026-01-01 · Fresh candidate fixture\n- Trigger: fixture\n- Rule: fixture rule\n- Scope: project\n- Evidence: 1\n- Status: candidate\n' >> "$SANDBOX/.claude/memory/LEARNINGS.md"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "consider /evolve" && fail "non-candidate Evidence must not leak to next entry (got: $out)" || pass "non-candidate Evidence must not leak to next entry"
out=$(echo '{"source":"compact"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -qi "compacted" && pass "compact source -> workspace-rescue line" || fail "compact source -> workspace-rescue line (got: $out)"

echo "== session-start.sh: build-plan continuation =="
mkdir -p "$SANDBOX/docs"
printf -- '- [x] **T-DONE** — finished\n- [ ] **T-NEXT** — first open task\n- [ ] **T-LATER** — second open task\n' > "$SANDBOX/docs/EXECUTION-PLAN.md"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "next unblocked task is T-NEXT" && pass "plan present -> first unticked task surfaced" || fail "plan present -> first unticked task surfaced (got: $out)"
printf -- '- [x] **T-DONE** — finished\n- [x] **T-NEXT** — also finished\n' > "$SANDBOX/docs/EXECUTION-PLAN.md"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "Build plan" && fail "all boxes ticked -> silent (got: $out)" || pass "all boxes ticked -> silent"
rm -f "$SANDBOX/docs/EXECUTION-PLAN.md"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "Build plan" && fail "no plan file -> silent (got: $out)" || pass "no plan file -> silent"

echo "== session-start.sh: recalibration staleness =="
STAMPF="$SANDBOX/.claude/memory/recalibrated-at"
# Bootstrapped sandbox: overwrite via printf (sed -i diverges BSD/GNU), restore via cp below.
printf '# Sandbox project\n\n- App stack: wired (fixture)\n' > "$SANDBOX/CLAUDE.md"
rm -f "$STAMPF"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "recalibrate" && pass "bootstrapped + no stamp -> stale nudge" || fail "bootstrapped + no stamp -> stale nudge (got: $out)"
date +%s > "$STAMPF"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "recalibrate" && fail "fresh stamp -> silent (got: $out)" || pass "fresh stamp -> silent"
echo 1750000000 > "$STAMPF"   # 2025-06-15: fixed past epoch, always >30d old — fixture never rots
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "recalibrate" && pass "old stamp -> stale nudge" || fail "old stamp -> stale nudge (got: $out)"
printf 'not-a-number\n' > "$STAMPF"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "recalibrate" && pass "garbage stamp -> treated stale, no crash" || fail "garbage stamp -> treated stale (got: $out)"
printf '# Sandbox project\n\n- App stack: NOT BOOTSTRAPPED — run /bootstrap.\n' > "$SANDBOX/CLAUDE.md"
rm -f "$STAMPF"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "recalibrate" && fail "un-bootstrapped -> staleness gated off (got: $out)" || pass "un-bootstrapped -> staleness gated off"

echo "== session-start.sh: heredity self-check =="
# Template identity + foreign origin = un-replicated copy (L-039). The
# template's own checkouts (no remote, or a remote named janus) stay silent.
printf '# Janus (template)\n\n- App stack: NOT BOOTSTRAPPED — run /bootstrap.\n' > "$SANDBOX/CLAUDE.md"
out=$(echo '{"source":"startup"}' | "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "retrofit" && fail "non-git dir -> no heredity nudge (got: $out)" || pass "non-git dir -> no heredity nudge"
HER="$SANDBOX/heredity"
git init -q -b main "$HER" 2>/dev/null || git init -q "$HER"
git -C "$HER" config user.email t@t
git -C "$HER" config user.name t
mkdir -p "$HER/.claude/memory" "$HER/.claude/hooks"
printf '# Janus (template)\n\n- App stack: NOT BOOTSTRAPPED — run /bootstrap.\n' > "$HER/CLAUDE.md"
git -C "$HER" remote add origin https://github.com/example/some-child.git
out=$(echo '{"source":"startup"}' | CLAUDE_PROJECT_DIR="$HER" "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "retrofit" && pass "template identity + foreign origin -> retrofit nudge" || fail "template identity + foreign origin -> retrofit nudge (got: $out)"
git -C "$HER" remote set-url origin https://github.com/example/janus.git
out=$(echo '{"source":"startup"}' | CLAUDE_PROJECT_DIR="$HER" "$SANDBOX/.claude/hooks/session-start.sh")
echo "$out" | grep -q "retrofit" && fail "template's own origin -> silent (got: $out)" || pass "template's own origin -> silent"

echo
if [ "$FAILS" -eq 0 ]; then
  echo "ALL SCAFFOLD TESTS PASSED"
  exit 0
else
  echo "$FAILS TEST(S) FAILED" >&2
  exit 1
fi
