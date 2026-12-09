#!/usr/bin/env bash
# True only for the branches agent-run.sh creates for day pull requests.
# CI uses this to apply the day allowlist to agent PRs, not human tooling PRs.
set -euo pipefail

case "${1:-}" in
  aoc/day[0-9][0-9]-*) exit 0 ;;
  *) exit 1 ;;
esac
