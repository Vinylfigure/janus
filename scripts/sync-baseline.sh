#!/usr/bin/env bash
# Bring this repo's copy of the Janus baseline up to an upstream release.
#
# Usage: scripts/sync-baseline.sh <upstream-checkout> <version>
#   Run from anywhere inside the child repo. <upstream-checkout> is a Janus
#   checkout at the release tag <version>; its baseline.txt lists the files.
#
# The lock file .janus-baseline records the upstream, the version last synced,
# and the sha256 of every baseline file as synced. A file whose current
# content still matches the lock is the child's untouched copy: it is
# updated, or deleted when the baseline drops it. A file that differs from
# the lock was edited here: it is kept and reported, never overwritten.
# A lock with no file entries means first adoption: every baseline file is
# written, and the result is for the operator to review.
#
# Output: one line per action — add, update, remove, kept-local, unchanged
# lines are not printed. Exit codes:
#   0  changes applied, no local edits kept    1  changes applied, local edits kept
#   3  already at <version>, nothing to do      4  first adoption applied
#   2  usage or input error
set -uo pipefail

UP="${1:-}"; VERSION="${2:-}"
{ [ -n "$UP" ] && [ -n "$VERSION" ]; } || { echo "usage: sync-baseline.sh <upstream-checkout> <version>" >&2; exit 2; }
[ -f "$UP/baseline.txt" ] || { echo "sync-baseline: no baseline.txt in $UP" >&2; exit 2; }
ROOT=$(cd "$(dirname "$0")/.." && pwd)
LOCK="$ROOT/.janus-baseline"
[ -f "$LOCK" ] || { echo "sync-baseline: no .janus-baseline lock in $ROOT (this repo has not opted in)" >&2; exit 2; }
sha() { sha256sum "$1" | cut -d' ' -f1; }

upstream=$(awk '$1=="upstream"{print $2}' "$LOCK")
[ -n "$upstream" ] || { echo "sync-baseline: lock names no upstream" >&2; exit 2; }
current=$(awk '$1=="version"{print $2}' "$LOCK")
[ "$current" = "$VERSION" ] && exit 3

# The new file list, validated: no absolute paths, no .., only the three roots.
NEW=$(grep -vE '^[[:space:]]*(#|$)' "$UP/baseline.txt" | sed 's/[[:space:]]*$//')
while IFS= read -r p; do
  case "$p" in
    /*|*..*) echo "sync-baseline: refusing path $p" >&2; exit 2 ;;
    .claude/*|scripts/*|docs/*) ;;
    *) echo "sync-baseline: path outside .claude/, scripts/, docs/: $p" >&2; exit 2 ;;
  esac
  [ -f "$UP/$p" ] || { echo "sync-baseline: upstream lacks listed file $p" >&2; exit 2; }
done <<< "$NEW"

locked() { awk -v p="$1" '$1=="sha256" && $3==p {print $2}' "$LOCK"; }
adopt=0
grep -q '^sha256 ' "$LOCK" || adopt=1

kept=0
declare -A keep=()
while IFS= read -r p; do
  dst="$ROOT/$p"; old=$(locked "$p"); new=$(sha "$UP/$p")
  if [ -f "$dst" ]; then
    have=$(sha "$dst")
    [ "$have" = "$new" ] && continue
    if [ "$adopt" -eq 0 ] && [ "$have" != "$old" ]; then
      echo "kept-local $p"; kept=1; keep[$p]=$old; continue
    fi
    echo "update $p"
  else
    if [ "$adopt" -eq 0 ] && [ -n "$old" ]; then
      echo "kept-local $p (deleted here)"; kept=1; keep[$p]=$old; continue
    fi
    echo "add $p"
  fi
  mkdir -p "$(dirname "$dst")"
  cp "$UP/$p" "$dst"
  [ -x "$UP/$p" ] && chmod +x "$dst"
done <<< "$NEW"

# Files the baseline dropped: remove the untouched ones, keep edited ones.
while IFS= read -r p; do
  [ -n "$p" ] || continue
  grep -qxF "$p" <<< "$NEW" && continue
  dst="$ROOT/$p"
  [ -f "$dst" ] || continue
  if [ "$(sha "$dst")" = "$(locked "$p")" ]; then
    echo "remove $p"; rm -f "$dst"
  else
    echo "kept-local $p (dropped upstream, edited here)"; kept=1
  fi
done < <(awk '$1=="sha256"{print $3}' "$LOCK")

# Rewrite the lock: the new version, and for each file the upstream hash it
# was synced at (a kept-local file keeps its old entry, so it stays marked as
# edited until someone reconciles it by hand).
{
  echo "upstream $upstream"
  echo "version $VERSION"
  while IFS= read -r p; do
    if [ -n "${keep[$p]+x}" ]; then
      [ -n "${keep[$p]}" ] && echo "sha256 ${keep[$p]} $p"
    else
      echo "sha256 $(sha "$UP/$p") $p"
    fi
  done <<< "$NEW"
} > "$LOCK.tmp" && mv "$LOCK.tmp" "$LOCK"

[ "$adopt" -eq 1 ] && exit 4
[ "$kept" -eq 1 ] && exit 1
exit 0
