#!/usr/bin/env bash
# Regression test: CI applies the day allowlist only to agent day branches.
set -uo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
CHECK="$REPO_ROOT/scripts/is-day-branch.sh"
failures=0

if [ ! -f "$CHECK" ]; then
  printf 'FAIL gate: missing %s\n' "$CHECK" >&2
  exit 1
fi

assert_branch() {
  local name="$1" expected="$2" branch="$3"
  if bash "$CHECK" "$branch"; then
    actual=0
  else
    actual=1
  fi
  if [ "$actual" = "$expected" ]; then
    printf 'PASS %s\n' "$name"
  else
    printf 'FAIL %s: expected exit %s, got %s\n' "$name" "$expected" "$actual" >&2
    failures=$((failures + 1))
  fi
}

assert_branch 'day part branch' 0 'aoc/day01-part1-issue7'
assert_branch 'day both-parts branch' 0 'aoc/day12-issue34'
assert_branch 'human tooling branch' 1 'feature/model-label'
assert_branch 'main' 1 'main'
assert_branch 'empty branch' 1 ''
assert_branch 'aoc branch without a numeric day' 1 'aoc/dayxx-issue1'

if [ "$failures" -ne 0 ]; then
  printf '%s test(s) failed\n' "$failures" >&2
  exit 1
fi
printf 'all day-branch gate tests passed\n'
