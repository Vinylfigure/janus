#!/usr/bin/env bash
# Bring this repo's copy of the Janus baseline up to an upstream release.
#
# Usage: scripts/sync-baseline.sh <upstream-checkout> <version>
#   Run from anywhere inside the child repo. <upstream-checkout> is a Janus
#   checkout at the release tag <version>; its baseline.txt lists the files.
#
# The lock file .janus-baseline records the upstream, the version last synced,
# and the sha256 of every baseline file as synced. A file whose content still
# matches the lock is the child's untouched copy: it is updated, or removed
# when the baseline drops it. A file that differs from the lock was edited
# here: it is kept and reported, never overwritten. A lock with no file
# entries means first adoption: every baseline file is written, local
# copies included, and the result is for the operator to review.
#
# Refuses (exit 2, nothing written) on any path that is absolute, contains
# `..` or whitespace, lies outside .claude/, scripts/, docs/, or passes
# through a symlink on either side; and on a malformed lock.
#
# Output: one line per action (add, update, remove, kept-local). Exit codes:
#   0  changes applied, nothing to review      1  changes applied, needs review:
#      a local edit was kept, or a file was removed (a removal follows the lock,
#      and the lock is not a protected file, so a person checks it)
#   3  already at <version>, nothing to do      4  first adoption applied
#   2  usage or input error
set -uo pipefail

UP="${1:-}"; VERSION="${2:-}"
{ [ -n "$UP" ] && [ -n "$VERSION" ]; } || { echo "usage: sync-baseline.sh <upstream-checkout> <version>" >&2; exit 2; }
die() { echo "sync-baseline: $1" >&2; exit 2; }

# This script is itself a baseline file, so a sync may replace it. Bash reads
# a script as it runs, so run from a private copy, never from the file we
# might overwrite.
if [ -z "${SYNC_BASELINE_SELF:-}" ] || [ "$0" != "$SYNC_BASELINE_SELF" ]; then
  root=$(cd "$(dirname "$0")/.." && pwd) || die "cannot find the repo root"
  self=$(mktemp) || die "mktemp failed"
  cp "$0" "$self" || die "cannot copy myself"
  SYNC_BASELINE_ROOT="$root" SYNC_BASELINE_SELF="$self" exec bash "$self" "$@"
fi
ROOT="$SYNC_BASELINE_ROOT"
trap 'rm -f "$SYNC_BASELINE_SELF"' EXIT

printf '%s' "$VERSION" | grep -qE '^[A-Za-z0-9._-]+$' || die "invalid version '$VERSION'"
UP=$(cd "$UP" 2>/dev/null && pwd) || die "no upstream checkout at $1"
[ -f "$UP/baseline.txt" ] && [ ! -L "$UP/baseline.txt" ] || die "no baseline.txt in $UP"
LOCK="$ROOT/.janus-baseline"
[ -f "$LOCK" ] && [ ! -L "$LOCK" ] || die "no .janus-baseline lock in $ROOT (this repo has not opted in)"
sha() { sha256sum "$1" | cut -d' ' -f1; }

valid_path() {  # a repo-relative path we are willing to touch
  case "$1" in
    ""|/*|*..*|*[[:space:]]*) return 1 ;;
    .claude/*|scripts/*|docs/*) return 0 ;;
    *) return 1 ;;
  esac
}
no_symlink() {  # <base> <path>: no component of base/path is a symlink
  local base=$1 rest=$2 cur=$1 part
  while [ -n "$rest" ]; do
    part=${rest%%/*}; [ "$part" = "$rest" ] && rest="" || rest=${rest#*/}
    cur="$cur/$part"
    [ -L "$cur" ] && return 1
  done
  return 0
}

# Read the lock (CRLF tolerated) and check every line before trusting any.
LOCKDATA=$(tr -d '\r' < "$LOCK")
upstream=""; current=""
declare -A OLD=()
while IFS= read -r line; do
  case "$line" in
    "") ;;
    "upstream "*) upstream=${line#upstream } ;;
    "version "*) current=${line#version } ;;
    "sha256 "*)
      set -f; set -- $line; set +f
      [ "$#" -eq 3 ] && printf '%s' "$2" | grep -qE '^[0-9a-f]{64}$' && valid_path "$3" \
        || die "malformed lock line: $line"
      OLD[$3]=$2 ;;
    *) die "malformed lock line: $line" ;;
  esac
done <<< "$LOCKDATA"
printf '%s' "$upstream" | grep -qE '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$' || die "lock names no valid upstream"
[ "$current" = "$VERSION" ] && exit 3
adopt=0; [ "${#OLD[@]}" -eq 0 ] && adopt=1

# The new file list: deduplicated and validated in full before anything moves.
NEW=$(tr -d '\r' < "$UP/baseline.txt" | grep -vE '^[[:space:]]*(#|$)' | sed 's/[[:space:]]*$//' | awk '!seen[$0]++')
[ -n "$NEW" ] || die "baseline.txt lists no files"
while IFS= read -r p; do
  valid_path "$p" || die "refusing manifest path '$p'"
  no_symlink "$UP" "$p" || die "upstream path passes through a symlink: $p"
  [ -f "$UP/$p" ] || die "upstream lacks listed file $p"
  no_symlink "$ROOT" "$p" || die "local path passes through a symlink: $p"
  [ ! -e "$ROOT/$p" ] || [ -f "$ROOT/$p" ] || die "local path is not a regular file: $p"
done <<< "$NEW"
for p in "${!OLD[@]}"; do
  no_symlink "$ROOT" "$p" || die "local path passes through a symlink: $p"
done

kept=0
declare -A KEEP=()
while IFS= read -r p; do
  dst="$ROOT/$p"; old=${OLD[$p]:-}; new=$(sha "$UP/$p")
  if [ -f "$dst" ]; then
    have=$(sha "$dst")
    [ "$have" = "$new" ] && continue
    if [ "$adopt" -eq 0 ] && [ "$have" != "$old" ]; then
      echo "kept-local $p"; kept=1; KEEP[$p]=$old; continue
    fi
    echo "update $p"
  else
    if [ "$adopt" -eq 0 ] && [ -n "$old" ]; then
      echo "kept-local $p (deleted here)"; kept=1; KEEP[$p]=$old; continue
    fi
    echo "add $p"
  fi
  mkdir -p "$(dirname "$dst")" || die "cannot create directory for $p"
  cp "$UP/$p" "$dst" || die "cannot write $p"
  if [ -x "$UP/$p" ]; then chmod +x "$dst"; else chmod -x "$dst"; fi
done <<< "$NEW"

# Files the baseline dropped: remove the untouched ones, keep edited ones.
for p in "${!OLD[@]}"; do
  grep -qxF "$p" <<< "$NEW" && continue
  dst="$ROOT/$p"
  [ -f "$dst" ] || continue
  if [ "$(sha "$dst")" = "${OLD[$p]}" ]; then
    echo "remove $p"; rm -f "$dst" || die "cannot remove $p"; kept=1
  else
    echo "kept-local $p (dropped upstream, edited here)"; kept=1
  fi
done

# Rewrite the lock: the new version, and for each file the upstream hash it
# was synced at. A kept-local file keeps its old entry (none if it had none),
# so it stays marked as edited until someone reconciles it by hand.
tmp="$LOCK.tmp"
{
  echo "upstream $upstream"
  echo "version $VERSION"
  while IFS= read -r p; do
    if [ -n "${KEEP[$p]+x}" ]; then
      if [ -n "${KEEP[$p]}" ]; then echo "sha256 ${KEEP[$p]} $p"; fi
    else
      echo "sha256 $(sha "$UP/$p") $p"
    fi
  done <<< "$NEW"
} > "$tmp" || { rm -f "$tmp"; die "cannot write the lock"; }
mv "$tmp" "$LOCK" || { rm -f "$tmp"; die "cannot replace the lock"; }

# AGENTS.md is generated from CLAUDE.md and is not itself a baseline file.
# When the generator changes, regenerate it here, or the child's own drift
# check fails the sync PR and it can never merge.
if [ -f "$ROOT/scripts/generate-agents-md.sh" ] && [ -f "$ROOT/CLAUDE.md" ] && [ -f "$ROOT/AGENTS.md" ]; then
  if ! bash "$ROOT/scripts/generate-agents-md.sh" --check "$ROOT/CLAUDE.md" "$ROOT/AGENTS.md" >/dev/null 2>&1; then
    bash "$ROOT/scripts/generate-agents-md.sh" "$ROOT/CLAUDE.md" "$ROOT/AGENTS.md" >/dev/null 2>&1 \
      || die "cannot regenerate AGENTS.md"
    echo "update AGENTS.md (regenerated)"
  fi
fi

[ "$adopt" -eq 1 ] && exit 4
[ "$kept" -eq 1 ] && exit 1
exit 0
