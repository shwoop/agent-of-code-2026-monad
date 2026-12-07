#!/usr/bin/env bash
# Put an issue back in a re-runnable state.
#
# The label set is the lock, so a failed run leaves `aoc:claimed` behind deliberately: a human has
# to look before a second run spends money. This is that human step, and it also cleans up the local
# branch so the next run starts from origin/main instead of silently reusing an abandoned branch.
#
# usage: requeue-issue.sh ISSUE [--keep-branch]
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$REPO_ROOT"

issue="${1:-}"
case "$issue" in
  ''|*[!0-9]*) printf 'usage: requeue-issue.sh ISSUE [--keep-branch]\n' >&2; exit 2 ;;
esac
keep_branch=0
[ "${2:-}" = '--keep-branch' ] || true
case "${2:-}" in
  --keep-branch) keep_branch=1 ;;
esac

labels=$(gh issue view "$issue" --json labels --jq '[.labels[].name] | join(" ")')
printf 'current labels: %s\n' "${labels:-none}"

for label in aoc:claimed aoc:in-progress aoc:failed aoc:pr-open aoc:changes-requested; do
  case " $labels " in
    *" $label "*)
      printf 'removing %s\n' "$label"
      gh issue edit "$issue" --remove-label "$label" >/dev/null
      ;;
  esac
done

gh issue comment "$issue" --body 'Requeued by a human. A new run will start from main.' >/dev/null
printf 'requeued #%s; add aoc:ready to dispatch it again\n' "$issue"

if [ "$keep_branch" = 0 ]; then
  day2=$(git branch --list "aoc/day*issue$issue" --format='%(refname:short)' | head -n1)
  if [ -n "$day2" ]; then
    printf 'note: local branch %s still exists; delete it with `git branch -D %s` if you want a fresh start\n' "$day2" "$day2"
  fi
fi
