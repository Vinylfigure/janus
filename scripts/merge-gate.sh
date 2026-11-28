#!/usr/bin/env bash
# Merge gate: decides whether one pull request may merge without the operator.
#
# Usage: scripts/merge-gate.sh <verified-head-sha> < pr.json
#   pr.json is `gh pr view <n> --json number,state,isDraft,isCrossRepository,labels,files,changedFiles,headRefOid`.
#
# Prints MERGE or "HOLD: <reason>". Exit codes:
#   0  merge   1  hold   2  usage or unreadable input
#
# The rule: a PR from this repository whose verify run passed on its current
# head merges, unless it is a draft, carries a hold label, or touches the
# files that decide what may merge and what agents may do (.github/ and
# .claude/settings.json). Every input that cannot be read holds — a failed
# read is never "nothing to object to".
set -uo pipefail

SHA="${1:-}"
[ -n "$SHA" ] || { echo "usage: merge-gate.sh <verified-head-sha> < pr.json" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "merge-gate.sh requires jq" >&2; exit 2; }
PR=$(cat)
printf '%s' "$PR" | jq -e 'type == "object"' >/dev/null 2>&1 || { echo "merge-gate: input is not a JSON object" >&2; exit 2; }

hold() { echo "HOLD: $1"; exit 1; }
field() { printf '%s' "$PR" | jq -r "$1" 2>/dev/null; }

[ "$(field '.state')" = "OPEN" ] || hold "PR is not open"
[ "$(field '.isCrossRepository')" = "false" ] || hold "PR does not come from this repository"
[ "$(field '.isDraft')" = "false" ] || hold "PR is a draft"
[ "$(field '.headRefOid')" = "$SHA" ] || hold "head moved since the verified run ($SHA)"

labels=$(field '[.labels[]?.name] | join(" ")')
for l in hold do-not-merge question: loop:hold; do
  case " $labels " in *" $l "*) hold "label $l" ;; esac
done

count=$(field '.changedFiles')
listed=$(field '.files | if type == "array" then length else "none" end')
case "$count$listed" in *[!0-9]*|"") hold "changed-file list unreadable" ;; esac
[ "$count" -gt 0 ] || hold "PR changes no files"
[ "$count" = "$listed" ] || hold "changed-file list incomplete ($listed of $count listed)"

protected=$(field '[.files[].path | select(startswith(".github/") or . == ".claude/settings.json")] | join(" ")')
[ -z "$protected" ] || hold "touches merge or permission files: $protected"

echo MERGE
exit 0
