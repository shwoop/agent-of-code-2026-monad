#!/usr/bin/env bash
# Enforce which files a day may touch.
#
# Reads changed paths (one per line) from stdin, or takes them as arguments, and compares them with
# scripts/allowed-paths.txt. Anything unmatched is printed and the exit code is 1.
#
# usage: check-surface.sh [--day NN] [PATH...]
#        git status --porcelain | awk '{$1=""; sub(/^ /, ""); print}' | check-surface.sh --day 7
#
# Without --day, {day} matches any day. That is the mode ci.yml uses, where the day is not known
# from the workflow context.
set -euo pipefail

REPO_ROOT="${AOC_REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
PATTERNS="$REPO_ROOT/scripts/allowed-paths.txt"

day=''
paths=()
while [ $# -gt 0 ]; do
  case "$1" in
    --day) day="${2:?--day needs a number}"; shift 2 ;;
    --patterns) PATTERNS="${2:?}"; shift 2 ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) printf 'check-surface: unknown option %s\n' "$1" >&2; exit 2 ;;
    *) paths+=("$1"); shift ;;
  esac
done

if [ "${#paths[@]}" -eq 0 ]; then
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    paths+=("$line")
  done
fi

case "$day" in
  '') dayglob='*' ;;
  *[!0-9]*) printf 'check-surface: --day must be numeric, got %s\n' "$day" >&2; exit 2 ;;
  *) dayglob=$(printf '%02d' "$day") ;;
esac

[ -f "$PATTERNS" ] || { printf 'check-surface: missing %s\n' "$PATTERNS" >&2; exit 2; }

denied=''
for path in ${paths[@]+"${paths[@]}"}; do
  # `git status --porcelain` can report a directory with a trailing slash; strip it, and treat the
  # directory itself as needing a matching directory pattern.
  path=${path%/}
  [ -n "$path" ] || continue
  allowed=0
  while IFS= read -r pattern; do
    case "$pattern" in ''|'#'*) continue ;; esac
    pattern=${pattern//\{day\}/$dayglob}
    pattern=${pattern//\*\*/\*}
    # shellcheck disable=SC2254  # unquoted: this is a glob match, by design
    case "$path" in $pattern) allowed=1; break ;; esac
  done <"$PATTERNS"
  if [ "$allowed" = 0 ]; then
    denied="$denied$path\n"
  fi
done

if [ -n "$denied" ]; then
  printf 'check-surface: these paths are outside the allowed set (%s):\n' "$PATTERNS" >&2
  printf '%b' "$denied" >&2
  exit 1
fi

printf 'check-surface: ok (%s path(s))\n' "${#paths[@]}"
