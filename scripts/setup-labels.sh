#!/usr/bin/env bash
# Create (or update) the labels that drive the issue -> PR state machine.
#
# Idempotent: safe to run any number of times. Colours are cosmetic but keep the board
# readable at a glance: blue = waiting on a human, yellow = in flight, green = done, red = failed.
set -euo pipefail

label() {
  local name="$1" colour="$2" description="$3"
  if gh label list --search "$name" --json name --jq '.[].name' 2>/dev/null | grep -qxF "$name"; then
    gh label edit "$name" --color "$colour" --description "$description" >/dev/null
    printf 'updated  %s\n' "$name"
  else
    gh label create "$name" --color "$colour" --description "$description" >/dev/null
    printf 'created  %s\n' "$name"
  fi
}

# Human-set gates.
label 'aoc:new'               'b60205' 'Filed by the issue form; not dispatched yet'
label 'aoc:ready'             '0e8a16' 'Human handoff: dispatch the agent for this issue'
label 'aoc:changes-requested' 'd93f0b' 'Human review feedback; re-run the agent on the open PR'
label 'aoc:hard'              '6f42c1' 'Escalate to the stronger model for this issue'

# Runner-owned states.
label 'aoc:claimed'    'fbca04' 'The runner has taken ownership of this issue'
label 'aoc:in-progress' 'fbca04' 'The agent is working on this issue right now'
label 'aoc:pr-open'    '1d76db' 'A pull request is open and waiting for review'
label 'aoc:done'       '0e8a16' 'Merged; nothing left to do'

# Terminal failure.
label 'aoc:failed' 'b60205' 'The agent could not produce a pull request; see the latest comment'
