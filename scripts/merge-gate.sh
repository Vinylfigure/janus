#!/usr/bin/env bash
# Merge gate: decides whether one pull request may merge without the operator.
#
# Usage: scripts/merge-gate.sh <verified-head-sha> <base-branch> < pr.json
#   pr.json is `gh pr view <n> --json state,isDraft,isCrossRepository,baseRefName,labels,files,changedFiles,headRefOid`.
#
# Prints MERGE or "HOLD: <reason>". Exit codes:
#   0  merge   1  hold   2  usage or unreadable input
#
# The rule: a PR from this repository into the base branch, whose verify run
# passed on its current head, merges — unless it is a draft, carries a hold
# label, or touches the files that decide what merges or what runs in every
# session (PROTECTED below). Input that does not have the expected shape
# holds: a failed read is never "nothing to object to".
set -uo pipefail

SHA="${1:-}"
BASE="${2:-}"
{ [ -n "$SHA" ] && [ -n "$BASE" ]; } || { echo "usage: merge-gate.sh <verified-head-sha> <base-branch> < pr.json" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "merge-gate.sh requires jq" >&2; exit 2; }
PR=$(cat)
printf '%s' "$PR" | jq -e 'type == "object"' >/dev/null 2>&1 || { echo "merge-gate: input is not a JSON object" >&2; exit 2; }

hold() { echo "HOLD: $1"; exit 1; }

# Paths whose change waits for the operator: workflows and repo settings, the
# gate itself, and Claude Code's settings and hooks. Matched case-insensitively:
# on a case-insensitive checkout `.Claude/` is `.claude/`.
PROTECTED='^(\.github/|\.claude/settings[^/]*\.json$|\.claude/hooks/|scripts/merge-gate\.sh$)'

# One shape check up front, so no later read can fail silently into a pass.
printf '%s' "$PR" | jq -e '
  (.state | type == "string") and
  (.isDraft | type == "boolean") and
  (.isCrossRepository | type == "boolean") and
  (.baseRefName | type == "string") and
  (.headRefOid | type == "string") and
  (.changedFiles | type == "number" and . == floor and . >= 0) and
  (.labels | type == "array") and all(.labels[]; type == "object" and (.name | type == "string")) and
  (.files | type == "array") and all(.files[]; type == "object" and (.path | type == "string"))
' >/dev/null 2>&1 || hold "PR data unreadable or missing a field"

field() { printf '%s' "$PR" | jq -r "$1"; }

[ "$(field '.state')" = "OPEN" ] || hold "PR is not open"
[ "$(field '.isCrossRepository')" = "false" ] || hold "PR does not come from this repository"
[ "$(field '.baseRefName')" = "$BASE" ] || hold "PR does not target $BASE"
[ "$(field '.isDraft')" = "false" ] || hold "PR is a draft"
[ "$(field '.headRefOid')" = "$SHA" ] || hold "head moved since the verified run ($SHA)"

while IFS= read -r l; do
  case "$l" in hold|do-not-merge|question:|loop:hold) hold "label $l" ;; esac
done < <(field '.labels[].name | ascii_downcase | gsub("^\\s+|\\s+$"; "")')

count=$(field '.changedFiles')
listed=$(field '.files | length')
[ "$count" -gt 0 ] || hold "PR changes no files"
[ "$count" = "$listed" ] || hold "changed-file list incomplete ($listed of $count listed; gh lists at most 100)"

protected=$(field '.files[].path' | grep -iE "$PROTECTED" | tr '\n' ' ')
[ -z "$protected" ] || hold "touches protected files: ${protected% }"

echo MERGE
exit 0
