#!/usr/bin/env bash
# Regression tests for issue #16: model selection comes from an optional
# `model:<openrouter-id>` issue label, with no hard-model escalation tier.
set -uo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SELECTOR="$REPO_ROOT/scripts/select-model.sh"
DEFAULT_MODEL='deepseek/deepseek-v4.1-flash-1017'

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
failures=0

labels_json() {
  local label
  for label in "$@"; do
    printf '%s\n' "$label"
  done | jq -R . | jq -sc '{labels: .}'
}

write_issue_json() {
  labels_json "$@" >"$tmp/aoc.json"
}

pass() {
  printf 'PASS %s\n' "$1"
}

fail() {
  printf 'FAIL %s: %s\n' "$1" "$2" >&2
  failures=$((failures + 1))
}

assert_selects() {
  local name="$1" expected="$2"
  shift 2
  write_issue_json "$@"
  local actual
  if ! actual=$(bash "$SELECTOR" "$tmp/aoc.json" "$DEFAULT_MODEL" 2>"$tmp/err"); then
    fail "$name" "selector exited nonzero: $(tr '\n' ' ' <"$tmp/err")"
    return
  fi
  if [ "$actual" != "$expected" ]; then
    fail "$name" "expected '$expected', got '$actual'"
    return
  fi
  pass "$name"
}

assert_rejects() {
  local name="$1" message="$2"
  shift 2
  write_issue_json "$@"
  local err
  err=$(bash "$SELECTOR" "$tmp/aoc.json" "$DEFAULT_MODEL" 2>&1 >/dev/null)
  if [ "$?" -eq 0 ]; then
    fail "$name" 'selector unexpectedly succeeded'
    return
  fi
  case "$err" in
    *"$message"*) pass "$name" ;;
    *) fail "$name" "expected error containing '$message', got '$err'" ;;
  esac
}

assert_selects 'no model label uses the default' \
  "$DEFAULT_MODEL" aoc:ready
assert_selects 'model label overrides the default' \
  'z-ai/glm-5.3-flash' aoc:ready 'model:z-ai/glm-5.3-flash'
assert_selects 'aoc:hard is inert' \
  "$DEFAULT_MODEL" aoc:hard
assert_selects 'model label wins when aoc:hard is also present' \
  'z-ai/glm-5.3-flash' aoc:hard 'model:z-ai/glm-5.3-flash'
assert_selects 'similar labels do not count' \
  "$DEFAULT_MODEL" 'modelish:z-ai/glm-5.3-flash'

assert_rejects 'multiple model labels are rejected' \
  'more than one model label' \
  'model:z-ai/glm-5.3-flash' 'model:anthropic/claude-sonnet-5.5'
assert_rejects 'empty model id is rejected' \
  'empty' 'model:'
assert_rejects 'model id without a slash is rejected' \
  'author/model' 'model:glm-5.3-flash'
assert_rejects 'model id with whitespace is rejected' \
  'whitespace' 'model:z-ai/glm-5.3-flash extra'
assert_rejects 'model id with a leading dash is rejected' \
  'leading dash' 'model:-z-ai/glm-5.3-flash'

if [ "$failures" -ne 0 ]; then
  printf '%s test(s) failed\n' "$failures" >&2
  exit 1
fi
printf 'all model-selection tests passed\n'
