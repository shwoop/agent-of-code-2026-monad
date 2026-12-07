#!/usr/bin/env bash
# THE entrypoint: one issue in, one pull request out.
#
# Stages (each one is a section below):
#   0 parse        issue body -> $WORK/{aoc.json,brief.md,sample.txt,expected.txt}
#   1 guard        claim the issue; refuse if it is already claimed or has a PR
#   2 branch       create or reuse the aoc/dayNN-partP-issueNN branch
#   3 fixtures     copy sample.txt/expected.txt into test/days/dayNN/
#   4 input        fetch the real input into inputs/ (skipped without AOC_SESSION)
#   5 agent        run pi
#   6 verify       build, test, diff-shape and non-empty-diff gates
#   7 answers      run the sample and the real input
#   8 commit       commit + push the branch
#   9 pr           open the pull request and update labels
#   10 report      cost, trace link, triage
#
# usage: agent-run.sh ISSUE [ci|local] [--dry-run] [--from-file FILE] [--stage-max N]
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$REPO_ROOT"

issue=''
mode='local'
dry_run=0
from_file=''
stage_max="${AOC_STAGE_MAX:-99}"

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    --from-file) from_file="${2:?}"; shift 2 ;;
    --stage-max) stage_max="${2:?}"; shift 2 ;;
    ci|local) mode="$1"; shift ;;
    -*) printf 'agent-run: unknown option %s\n' "$1" >&2; exit 2 ;;
    *) issue="$1"; shift ;;
  esac
done

[ -n "$issue" ] || { printf 'usage: agent-run.sh ISSUE [ci|local] [--dry-run]\n' >&2; exit 2; }
[ -z "$from_file" ] || dry_run=1

RUN_ID=${GITHUB_RUN_ID:-"local-$(date +%Y%m%dT%H%M%S)"}
WORK=${AOC_WORK_ROOT:-/tmp/aoc}/$issue
mkdir -p "$WORK"
LOG="$WORK/run.log"
: >"$LOG"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "$LOG"; }

# --- gh helpers ------------------------------------------------------------------------------
# Every mutation goes through these so --dry-run is trustworthy: nothing else may call gh for
# writes, and reads are skipped entirely when a fixture is supplied. Failures are surfaced on
# stderr, because a silent exit code is the hardest thing to debug from a CI log.
ghw() {
  if [ "$dry_run" = 1 ]; then
    printf '  [dry-run] gh %s\n' "$*" | tee -a "$LOG"
    return 0
  fi
  local out
  if ! out=$(gh "$@" 2>&1); then
    printf 'gh %s failed:\n%s\n' "$*" "$out" | tee -a "$LOG" >&2
    return 1
  fi
  printf '%s\n' "$out" >>"$LOG"
}

label_add() { log "label +$1"; ghw issue edit "$issue" --add-label "$1"; }
label_remove() { log "label -$1"; ghw issue edit "$issue" --remove-label "$1"; }
comment() {
  log 'comment'
  if [ "$dry_run" = 1 ]; then
    ghw issue comment "$issue" --body "$1"
  else
    ghw issue comment "$issue" --body "$1"
  fi
}

has_label() {
  if [ -n "$from_file" ]; then
    case " ${AOC_LABELS:-aoc:ready} " in *" $1 "*) return 0 ;; *) return 1 ;; esac
  fi
  gh issue view "$issue" --json labels --jq '[.labels[].name] | join(" ")' |
    grep -qwF -- "$1"
}

fail() {
  local reason="$1"
  log "FAILED: $reason"
  printf '%s\n\n%s\n' \
    "The agent could not produce a pull request: $reason" \
    '```' >"$WORK/fail.md"
  tail -n 40 "$LOG" >>"$WORK/fail.md"
  printf '```\n' >>"$WORK/fail.md"
  if [ "$dry_run" != 1 ]; then
    label_remove aoc:in-progress || true
    label_add aoc:failed || true
    gh issue comment "$issue" --body-file "$WORK/fail.md" >>"$LOG" 2>&1 || true
  fi
  exit 1
}

stage() {
  STAGE_NUMBER=$1
  STAGE_NAME=$2
  if [ "$STAGE_NUMBER" -gt "$stage_max" ]; then
    log "stage $STAGE_NUMBER ($STAGE_NAME) skipped: --stage-max $stage_max"
    exit 0
  fi
  log "=== stage $STAGE_NUMBER: $STAGE_NAME ==="
  export AOC_STAGE="$STAGE_NUMBER"
  export AOC_STAGE_NAME="$STAGE_NAME"
}

on_error() {
  local code=$?
  fail "unexpected error in stage ${AOC_STAGE:-?} (${AOC_STAGE_NAME:-?}) while running: ${BASH_COMMAND} (exit $code)"
}
trap on_error ERR

# --- stage 0: parse --------------------------------------------------------------------------
stage 0 parse
parse_args=(--work "$WORK")
[ -z "$from_file" ] || parse_args=("${parse_args[@]}" --from-file "$from_file")
scripts/parse-issue.sh "$issue" "${parse_args[@]}" >>"$LOG" ||
  fail 'the issue body could not be parsed; see the log below'

day=$(jq -r .day "$WORK/aoc.json")
part=$(jq -r .part "$WORK/aoc.json")
day2=$(printf '%02d' "$day")
fixture="test/days/day$day2"
if [ "$part" = both ]; then
  branch="aoc/day$day2-issue$issue"
else
  branch="aoc/day$day2-part$part-issue$issue"
fi
export AOC_DAY="$day" AOC_PART="$part" AOC_ISSUE="$issue" AOC_BRANCH="$branch"
export AOC_FIXTURE="$fixture"
log "day=$day part=$part branch=$branch"

# --- stage 1: guard --------------------------------------------------------------------------
stage 1 guard
if has_label aoc:claimed || has_label aoc:pr-open || has_label aoc:done; then
  log 'issue is already claimed, has an open PR, or is done — nothing to do'
  exit 0
fi
label_remove aoc:ready || true
label_add aoc:claimed
label_add aoc:in-progress
if [ -z "$from_file" ] && [ -n "${AOC_ASSIGNEE:-}" ]; then
  # Only when the token can resolve a login: the default GITHUB_TOKEN belongs to an app, and
  # `@me` does not resolve for an app. The label, not the assignee, is the lock either way.
  ghw issue edit "$issue" --add-assignee "$AOC_ASSIGNEE"
fi
comment "Claimed by run \`$RUN_ID\` ($mode)."

log 'stages 0-1 complete'
