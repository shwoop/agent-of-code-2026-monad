#!/usr/bin/env bash
# Stop tracking puzzle text that is already in the index, before a repository goes public.
#
# IMPORTANT: this does not rewrite history. Commits that already contain a sample input still
# contain it, and a public repository exposes all of them. Read the warning this prints before you
# flip visibility; "A clean public repository" below is the recipe that actually works.
#
# usage: scrub-fixtures.sh [--dry-run]
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$REPO_ROOT"

dry_run=0
[ "${1:-}" = '--dry-run' ] && dry_run=1

tracked=$(git ls-files 'test/days/*/sample.txt' 'test/days/*/expected.txt')
if [ -z "$tracked" ]; then
  printf 'scrub: no tracked fixtures; nothing to do\n'
else
  printf 'scrub: untracking %s file(s):\n' "$(printf '%s\n' "$tracked" | wc -l | tr -d ' ')"
  printf '%s\n' "$tracked" | sed 's/^/  /'
  if [ "$dry_run" = 1 ]; then
    printf 'scrub: --dry-run, leaving the index alone\n'
  else
    # shellcheck disable=SC2086  # word splitting is the point: a list of paths
    git rm --quiet --cached $tracked
    printf 'scrub: untracked (the working tree copies are kept)\n'
  fi
fi

if ! grep -q 'test/days/\*/sample.txt' .gitignore 2>/dev/null; then
  printf 'scrub: warning: .gitignore does not cover test/days/*/sample.txt\n'
fi

cat <<'WARN'

History is not clean yet. Those files still exist in every commit that added them, and a public
repository exposes history. Two honest options:

  1. Start the public repository from a scrubbed tree (simplest, recommended):

       git checkout --orphan public-clean
       git rm -r --cached .
       git add -A
       git commit -m "Advent of Code 2026 (history scrubbed)"
       git remote add public git@github.com:OWNER/aoc2026.git
       git push public public-clean:main

  2. Rewrite this repository's history with `git filter-repo --path test/days --invert-paths`,
     then force-push. Destructive, and it invalidates every clone.

Also check the issues: issue bodies and comments are not in git history, so they need their own
pass before the repository becomes readable by the world.
WARN
