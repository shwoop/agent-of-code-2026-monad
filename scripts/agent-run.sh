#!/usr/bin/env bash
# THE entrypoint: one issue in, one pull request out.
#
# Stages:
#   0 parse     issue body -> $WORK/{aoc.json,brief.md,sample.txt,expected.txt}
#   1 guard     claim the issue; refuse if it is already claimed, PR'd or done
#   2 branch    create or reuse the aoc/... branch
#   3 scaffold  create the day module and apply the fixtures
#   4 inputs    fetch the statement and the real input ($WORK only, never committed)
#   5 feedback  revise runs only: reviewer feedback newer than the last commit
#   6 agent     run pi, then check that it actually did something
#   7 verify    build, test, sample parity, file-surface and non-empty-diff gates
#   8 answers   run sample and real input for the PR body
#   9 commit    commit the branch
#   10 pr       push, open the pull request, move the labels
#   11 report   cost, session id, optional triage
#
# usage: agent-run.sh ISSUE [ci|local] [--dry-run] [--from-file FILE] [--stage-max N]
#
# Portability: macOS ships bash 3.2, so no mapfile, no associative arrays, and empty arrays are
# expanded with the ${a[@]+"${a[@]}"} idiom.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
cd "$REPO_ROOT"

issue=''
mode='local'
dry_run=0
from_file=''
REVISE=0
stage_max="${AOC_STAGE_MAX:-99}"

while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) dry_run=1; shift ;;
    --revise) REVISE=1; shift ;;
    --from-file) from_file="${2:?}"; shift 2 ;;
    --stage-max) stage_max="${2:?}"; shift 2 ;;
    ci|local) mode="$1"; shift ;;
    -*) printf 'agent-run: unknown option %s\n' "$1" >&2; exit 2 ;;
    *) issue="$1"; shift ;;
  esac
done

[ -n "$issue" ] || { printf 'usage: agent-run.sh ISSUE [ci|local] [--dry-run]\n' >&2; exit 2; }
[ -z "$from_file" ] || dry_run=1

START_BRANCH=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || printf '')
RUN_ID=${GITHUB_RUN_ID:-"local-$(date +%Y%m%dT%H%M%S)"}
WORK=${AOC_WORK_ROOT:-/tmp/aoc}/$issue
mkdir -p "$WORK"
LOG="$WORK/run.log"
: >"$LOG"

# Helpers are run from a snapshot taken before any branch switch. A pull request branch created
# before a harness change does not contain the newer helpers, and the runner must not care: it
# operates on old branches by design (that is what a revise run is).
HELPERS="$WORK/helpers"
mkdir -p "$HELPERS"
cp "$REPO_ROOT"/scripts/*.sh "$REPO_ROOT"/scripts/allowed-paths.txt "$HELPERS"/
export AOC_REPO_ROOT="$REPO_ROOT"

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "$LOG"; }

# --- configuration ---------------------------------------------------------------------------
PI_PROVIDER=${PI_PROVIDER:-openrouter}
# The id that actually answers on this account; `deepseek-v4.1-flash` without the date suffix
# 400s from one of its upstreams.
PI_MODEL=${PI_MODEL:-deepseek/deepseek-v4.1-flash-1017}
PI_THINKING=${PI_THINKING:-high}
PI_TIMEOUT=${PI_TIMEOUT:-25m}
PI_TOOLS=${PI_TOOLS:-read,bash,edit,write,grep,find,ls}
# Official Langfuse plugin, pinned. Traces a no-op when LANGFUSE_* keys are absent.
LANGFUSE_PLUGIN=${LANGFUSE_PLUGIN:-npm:@langfuse/pi-observability-plugin@0.1.2}

PI_INSTRUCTIONS='Solve the task described in the attached brief. Follow .pi/AGENTS.md exactly.
Work only inside the files it allows. You may run cabal. Do not commit, push, or contact
adventofcode.com; the harness does the git work. Finish only when `cabal test all` is green.'

# --- gh helpers ------------------------------------------------------------------------------
# Every mutation goes through ghw so --dry-run is trustworthy and failures are visible: a silent
# exit code is the hardest thing to debug from a CI log.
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
comment() { log 'comment'; ghw issue comment "$issue" --body "$1"; }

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
  {
    printf 'The agent could not produce a pull request: %s\n\n' "$reason"
    printf '```text\n'
    tail -n 40 "$LOG"
    printf '```\n'
  } >"$WORK/fail.md"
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

# epoch -> ISO-8601 UTC. `git log --format=%cI` keeps the committer's own offset (+01:00), and
# GitHub's timestamps are UTC with a Z, so string comparison across the two silently fails.
to_utc_iso() {
  local epoch="$1"
  if date -u -r 0 +%s >/dev/null 2>&1; then
    date -u -r "$epoch" +%Y-%m-%dT%H:%M:%SZ
  else
    date -u -d "@$epoch" +%Y-%m-%dT%H:%M:%SZ
  fi
}

# `timeout` is coreutils, absent on macOS by default.
with_timeout() {
  if command -v timeout >/dev/null 2>&1; then
    timeout "$PI_TIMEOUT" "$@"
  else
    "$@"
  fi
}

# --- remote access ---------------------------------------------------------------------------
# The checkout has no stored credentials (persist-credentials: false, deliberately: the agent gets a
# shell in this tree). In CI every fetch and push therefore has to carry the token in a one-shot URL,
# and fetch has to be told the ref to update, because a URL is not a remote with tracking refs.
REMOTE_URL="origin"
if [ -n "${AOC_PUSH_TOKEN:-}" ]; then
  if [ -z "${GITHUB_REPOSITORY:-}" ]; then
    fail 'AOC_PUSH_TOKEN is set but GITHUB_REPOSITORY is not'
  fi
  REMOTE_URL="https://x-access-token:${AOC_PUSH_TOKEN}@github.com/${GITHUB_REPOSITORY}.git"
fi

# fetch_ref <remote-ref> <local-tracking-ref>
fetch_ref() {
  if ! git fetch --quiet "$REMOTE_URL" "$1:$2" 2>>"$LOG"; then
    log 'fetch failed; last lines of the git error:'
    tail -n 10 "$LOG" | sed 's/^/  /' | tee -a "$LOG" >&2
    return 1
  fi
}

# --- stage 0: parse --------------------------------------------------------------------------
stage 0 parse
parse_args=(--work "$WORK")
[ -z "$from_file" ] || parse_args=(--work "$WORK" --from-file "$from_file")
"$HELPERS/parse-issue.sh" "$issue" ${parse_args[@]+"${parse_args[@]}"} >>"$LOG" ||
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
export AOC_DAY="$day" AOC_PART="$part" AOC_ISSUE="$issue"
export AOC_BRANCH="$branch" AOC_FIXTURE="$fixture"
log "day=$day part=$part branch=$branch"

# --- stage 1: guard --------------------------------------------------------------------------
stage 1 guard
if [ "$REVISE" = 1 ]; then
  # A revise run is already owned; it only refuses when there is nothing to revise, which stage 2
  # checks once it can see the pull request.
  label_remove aoc:changes-requested || true
  label_add aoc:in-progress
  log 'revise run: keeping the existing claim'
else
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
fi

# --- stage 2: branch -------------------------------------------------------------------------
stage 2 branch
if [ "$dry_run" = 1 ]; then
  log "  [dry-run] would switch to $branch from origin/main"
  pr_number=''
else
pr_number=''
if [ "$REVISE" = 1 ]; then
  pr_json=$(gh pr list --head "$branch" --state open --json number,url --jq '.[0] // empty')
  [ -n "$pr_json" ] || fail "no open pull request on $branch to revise"
  pr_number=$(printf '%s' "$pr_json" | jq -r .number)
  export AOC_PR="$pr_number"
  fetch_ref "$branch" "refs/remotes/origin/$branch" || fail "could not fetch $branch from the remote"
  git switch --quiet --force-create "$branch" "origin/$branch"
  log "revising pull request #$pr_number on $branch"
else
  if git rev-parse --verify --quiet "refs/heads/$branch" >/dev/null; then
    log "reusing branch $branch"
    git switch --quiet "$branch"
  else
    if [ -n "$(git status --porcelain)" ] && [ "$mode" = local ]; then
      fail 'working tree is dirty; commit or stash before running the agent'
    fi
    fetch_ref main refs/remotes/origin/main || fail 'could not fetch main from the remote'
    git switch --quiet --create "$branch" origin/main
    log "created $branch from origin/main"
  fi
fi
fi

# --- stage 3: scaffold -----------------------------------------------------------------------
stage 3 scaffold
if [ "$dry_run" = 1 ]; then
  log "  [dry-run] would scaffold day $day2 and write fixtures to $fixture"
else
  "$HELPERS/new-day.sh" "$day" >>"$LOG"
  mkdir -p "$fixture"
  if [ "$(jq -r .has_fixtures "$WORK/aoc.json")" = true ]; then
    cp "$WORK/sample.txt" "$fixture/sample.txt"
    cp "$WORK/expected.txt" "$fixture/expected.txt"
    log "fixtures written to $fixture"
  else
    log 'no fixtures in the issue: the agent derives them from the statement'
  fi
fi

# --- stage 4: input --------------------------------------------------------------------------
stage 4 inputs
if [ "$dry_run" = 1 ]; then
  log "  [dry-run] would fetch the statement and inputs/day$day2.txt"
  log 'dry run complete: stages 0-4 checked, nothing written'
  exit 0
fi

# The statement is the task. Unlike the real input there is no degraded mode without it.
if [ "$(jq -r .has_statement "$WORK/aoc.json")" != true ]; then
  if "$HELPERS/fetch-puzzle.sh" "$day" "$WORK/puzzle.md" >>"$LOG" 2>&1; then
    {
      printf '\n## Statement (fetched)\n\n'
      cat "$WORK/puzzle.md"
    } >>"$WORK/brief.md"
    lines=$(wc -l <"$WORK/puzzle.md" | tr -d ' ')
    log "statement fetched: $lines lines, into \$WORK only"
  else
    fail 'no statement in the issue and fetch-puzzle.sh could not fetch one'
  fi
fi
"$HELPERS/fetch-input.sh" "$day" >>"$LOG" || log 'input fetch failed; continuing in sample-only mode'
input_file="inputs/day$day2.txt"
if [ -s "$input_file" ]; then
  export AOC_HAVE_INPUT=1
else
  export AOC_HAVE_INPUT=0
  log 'no real input available: sample-only mode'
fi

# --- stage 5: feedback -----------------------------------------------------------------------
# Revise runs only. Kept in its own stage so `--stage-max 4` exercises the whole pipeline without
# needing an open pull request to collect feedback from.
if [ "$REVISE" = 1 ]; then
  stage 5 feedback
  since=$(to_utc_iso "$(git log -1 --format=%ct)")
  "$HELPERS/collect-feedback.sh" "$issue" "$pr_number" --since "$since" >"$WORK/feedback.md" 2>>"$LOG" ||
    log 'could not collect feedback; continuing with the existing brief'
  if [ -s "$WORK/feedback.md" ]; then
    {
      printf '\n## Reviewer feedback (newer than the last commit)\n\n'
      printf 'Address this on the existing branch. Do not rewrite unrelated code.\n\n'
      cat "$WORK/feedback.md"
    } >>"$WORK/brief.md"
    log "feedback collected: $(wc -l <"$WORK/feedback.md" | tr -d ' ') line(s)"
  elif [ "${AOC_REVISE_ANYWAY:-0}" != 1 ]; then
    # Nothing to act on. Failing here, instead of starting a model that would correctly decide
    # there is no work, is the cheapest guard available; AOC_REVISE_ANYWAY=1 overrides it.
    fail 'no reviewer feedback newer than the last commit; comment on the PR, then requeue'
  else
    log 'no reviewer feedback, continuing anyway (AOC_REVISE_ANYWAY=1)'
  fi
fi

# --- stage 6: agent --------------------------------------------------------------------------
stage 6 agent
if ! PI_MODEL=$(bash "$HELPERS/select-model.sh" \
    "$WORK/aoc.json" "$PI_MODEL" 2>"$WORK/model-error.txt")
then
  fail "model selection failed: $(cat "$WORK/model-error.txt")"
fi
log "model=$PI_MODEL thinking=$PI_THINKING provider=$PI_PROVIDER"
run_started=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# --- tracing ---------------------------------------------------------------------------------
# The official Langfuse plugin is installed into the effective agent directory: the hermetic one in
# CI, the operator's own locally. Installing (rather than passing -e npm:...) means a network blip
# costs the trace, not the run, because a failed install is only logged.
AOC_TRACED=0
if [ "${AOC_TRACE:-1}" = 1 ] && [ -n "${LANGFUSE_PUBLIC_KEY:-}" ] && [ -n "${LANGFUSE_SECRET_KEY:-}" ]
then
  export LANGFUSE_TRACING_ENVIRONMENT="${LANGFUSE_TRACING_ENVIRONMENT:-aoc-agent}"
  pi_dir_args=''
  if [ "$mode" = ci ]; then
    mkdir -p "$WORK/pi-agent"
    # The container image pre-installs the plugin in PI_CODING_AGENT_DIR (#26);
    # seed the hermetic dir from there so has_plugin finds it without a per-run
    # `pi install`. Named explicitly rather than as ~/.pi/agent: a container job
    # runs with HOME=/github/home, so the image's build-time $HOME is not it.
    seed_dir="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
    if [ -d "$seed_dir" ]; then
      cp -a "$seed_dir/." "$WORK/pi-agent/" 2>>"$LOG" || true
    fi
    pi_dir_args="--agent-dir $WORK/pi-agent"
  fi
  # shellcheck disable=SC2086  # pi_dir_args is one optional flag pair or nothing
  has_plugin() { pi $pi_dir_args list 2>/dev/null | grep -q 'pi-observability-plugin'; }
  install_plugin() { pi $pi_dir_args install "$LANGFUSE_PLUGIN" >>"$LOG" 2>&1; }
  if has_plugin; then
    AOC_TRACED=1
    log "langfuse: plugin present (environment $LANGFUSE_TRACING_ENVIRONMENT)"
  elif install_plugin; then
    AOC_TRACED=1
    log "langfuse: plugin installed (environment $LANGFUSE_TRACING_ENVIRONMENT)"
  else
    log 'langfuse: plugin install failed, continuing untraced'
  fi
else
  log 'langfuse: tracing off (no keys, or AOC_TRACE=0)'
fi
export AOC_TRACED

run_pi() {
  # `--continue` needs a previous session for this id. In CI the agent directory is fresh on every
  # runner, so a revise run there is a new conversation that reads the diff and the feedback
  # instead. Locally both the session and the working tree survive, so it genuinely continues.
  # A revise run resumes the issue's own session; everything else creates or reopens it by id.
  # --session and --session-id are mutually exclusive in pi, and --continue cannot be combined
  # with --session-id at all.
  local session_args
  if [ "$REVISE" = 1 ] && [ "$mode" = local ]; then
    session_args="--session aoc-$issue"
  else
    session_args="--session-id aoc-$issue"
  fi
  # shellcheck disable=SC2086  # session_args is exactly one flag and one value
  with_timeout pi --print --mode json \
    --provider "$PI_PROVIDER" --model "$PI_MODEL" --thinking "$PI_THINKING" \
    --tools "$PI_TOOLS" --approve \
    $session_args \
    "$@" \
    "@$WORK/brief.md" "$PI_INSTRUCTIONS"
}

# A fresh agent directory in CI keeps the run hermetic; locally we reuse ~/.pi/agent for its
# stored provider credentials.
if [ "$mode" = ci ]; then
  mkdir -p "$WORK/pi-agent"
  run_pi --agent-dir "$WORK/pi-agent" >"$WORK/pi-events.jsonl" 2>"$WORK/pi-stderr.log" || {
    code=$?
    tail -n 20 "$WORK/pi-stderr.log" >>"$LOG" 2>/dev/null || true
    if [ "$code" = 124 ]; then
      fail "pi timed out after $PI_TIMEOUT"
    fi
    fail "pi exited $code"
  }
else
  run_pi >"$WORK/pi-events.jsonl" 2>"$WORK/pi-stderr.log" || {
    code=$?
    tail -n 20 "$WORK/pi-stderr.log" >>"$LOG" 2>/dev/null || true
    if [ "$code" = 124 ]; then
      fail "pi timed out after $PI_TIMEOUT"
    fi
    fail "pi exited $code"
  }
fi

# pi exits 0 even when the provider rejects every request, so the event stream is the truth.
agent_errors=$(jq -rs '
  [ .[] | select(.type == "message_end" and .message.role == "assistant")
         | select(.message.stopReason == "error")
         | (.message.errorMessage // "unknown provider error") ]
  | unique | join("; ")' "$WORK/pi-events.jsonl" 2>/dev/null || printf '')
if [ -n "$agent_errors" ]; then
  fail "the model returned an error: $agent_errors"
fi

turns=$(jq -rs '[.[] | select(.type == "turn_start")] | length' "$WORK/pi-events.jsonl" 2>/dev/null || printf '?')
cost=$(jq -rs '[.[] | select(.type == "message_end" and .message.role == "assistant")
                       | (.message.usage.cost.total // 0)] | add // 0' "$WORK/pi-events.jsonl" 2>/dev/null || printf '0')
# Floating-point totals print as 0.0014048139999999999; round for anything a human reads.
cost=$(awk -v c="$cost" 'BEGIN { printf "%.6f", c + 0 }')
log "agent done: turns=$turns cost=\$$cost"

trace_url=''
if [ "$AOC_TRACED" = 1 ]; then
  # The plugin flushes on shutdown; give the API a moment before asking for the newest trace.
  sleep 5
  trace_url=$(bash "$HELPERS/langfuse-link.sh" --since "$run_started" \
    --environment "$LANGFUSE_TRACING_ENVIRONMENT" --model "$PI_MODEL" 2>/dev/null || true)
  if [ -n "$trace_url" ]; then
    log "langfuse: $trace_url"
  else
    log 'langfuse: trace not found yet (this is not fatal)'
  fi
fi

# --- stage 7: verify -------------------------------------------------------------------------
stage 7 verify
cabal build all --enable-tests >>"$LOG" 2>&1 || fail 'the project does not build'
cabal test all >>"$LOG" 2>&1 || fail 'the test suite fails'

if [ -s "$fixture/expected.txt" ]; then
  # The same grammar the test suite reads: blank lines and `#` comments are skipped, everything else
  # is `PART: ANSWER`. test/Spec.hs (readExpected) owns this definition; keep the two in step, or a
  # fixture the tests accept fails here with a message about a part called `#` (issue #14).
  while read -r p want; do
    case "$p" in
      1|2) ;;
      *) fail "expected.txt has a line that is not 'PART: ANSWER': '$p $want'" ;;
    esac
    got=$(cabal -v0 run aoc2026 -- "$day" "$p" "$fixture/sample.txt" 2>>"$LOG" || true)
    [ "$got" = "$want" ] || fail "part $p on the sample returned '$got', expected '$want'"
    log "sample part $p: $got ok"
  done < <(grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$fixture/expected.txt" \
    | sed 's/^\([12]\): /\1 /')
else
  log 'no expected.txt: sample parity not checked (fixtures are gitignored)'
fi

changed=$(git status --porcelain --untracked-files=all | sed 's/^...//')
if [ -z "$changed" ]; then
  fail 'the agent did not change any file'
fi
printf '%s\n' "$changed" | "$HELPERS/check-surface.sh" --day "$day" >>"$LOG" 2>&1 ||
  fail 'the agent touched files outside the allowed surface; see the log'
log 'verify ok'

# --- stage 8: answers ------------------------------------------------------------------------
stage 8 answers
answers_md="$WORK/answers.md"
answers_plain="$WORK/answers.txt"
: >"$answers_md"
: >"$answers_plain"
for p in 1 2; do
  case "$part" in
    1) [ "$p" = 2 ] && continue ;;
    2) [ "$p" = 1 ] && continue ;;
  esac
  sample=$(cabal -v0 run aoc2026 -- "$day" "$p" "$fixture/sample.txt" 2>/dev/null || printf 'error')
  if [ "$AOC_HAVE_INPUT" = 1 ]; then
    real=$(cabal -v0 run aoc2026 -- "$day" "$p" "$input_file" 2>/dev/null || printf 'error')
  else
    real='not computed (no AOC_SESSION)'
  fi
  printf -- '- part %s: `%s`  (sample: `%s`)\n' "$p" "$real" "$sample" >>"$answers_md"
  printf 'part %s: %s   (sample: %s)\n' "$p" "$real" "$sample" >>"$answers_plain"
done
if [ "${AOC_ANSWER_RECIPIENT:-}" = '' ]; then
  cat "$answers_md" >>"$LOG"
else
  log 'answers withheld from the log (encrypted mode)'
fi

# Where the answers go: ciphertext in the repository when a recipient is configured, otherwise the
# pull request body. A public repository should always take the first path.
# There is no "publish the answer in the clear" path. Three outcomes only: ciphertext in the repo, a
# local-only print for the operator, or a hard failure in CI.
ANSWER_SINK=none
answer_file=''
if [ -n "${AOC_ANSWER_RECIPIENT:-}" ]; then
  if answer_file=$("$HELPERS/record-answers.sh" "$day" "$part" \
      <"$answers_plain" 2>>"$LOG"); then
    ANSWER_SINK=file
    log "answers encrypted to $answer_file"
  else
    # A recipient is configured, so ciphertext is expected. Publishing the answer instead would be a
    # silent downgrade on exactly the repository this protects: fail loudly.
    fail 'answer encryption failed although AOC_ANSWER_RECIPIENT is set; refusing to publish the answer'
  fi
elif [ "$mode" = local ]; then
  # The operator is at the keyboard, so showing the value here is the point of running locally. It is
  # printed to the terminal and the log, and never written into the pull request.
  ANSWER_SINK=local
  log 'AOC_ANSWER_RECIPIENT not set: answers shown locally only, not published'
  cat "$answers_plain" | sed 's/^/  /' | tee -a "$LOG" >&2
else
  fail 'AOC_ANSWER_RECIPIENT is required in ci mode: the answer is never published in the clear'
fi

# --- stage 9: commit -------------------------------------------------------------------------
stage 9 commit
if [ "$mode" = ci ]; then
  export GIT_AUTHOR_NAME="${GIT_AUTHOR_NAME:-aoc-agent}"
  export GIT_AUTHOR_EMAIL="${GIT_AUTHOR_EMAIL:-aoc-agent@users.noreply.github.com}"
  export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
  export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
fi
git add -A
if git diff --cached --quiet; then
  fail 'nothing staged after verification'
fi
commit_subject="Day $day2 part $part: solve from issue #$issue"
if [ "$REVISE" = 1 ]; then
  commit_subject="Day $day2 part $part: address review on #$issue"
fi
git commit --quiet --message "$commit_subject" --message "Closes #$issue" --message \
  "turns: $turns, cost: \$$cost, model: $PI_MODEL" || fail 'git commit failed'
log "committed $(git rev-parse --short HEAD)"

# --- stage 10: pr -----------------------------------------------------------------------------
stage 10 pr
if [ "$dry_run" = 1 ]; then
  log "would push $branch and open a pull request"
else
  git push --quiet "$REMOTE_URL" "HEAD:refs/heads/$branch" || fail 'could not push the branch'
  # Upstream tracking is a convenience, not a requirement: set it only when the tracking ref exists.
  if git rev-parse --verify --quiet "refs/remotes/origin/$branch" >/dev/null; then
    git branch --quiet --set-upstream-to="origin/$branch" "$branch" 2>>"$LOG" || true
  fi
  if command -v git-ai >/dev/null 2>&1; then
    # AI-authorship notes live in refs/notes/*, which a plain push does not send -- and they contain
    # prompts, so on a repository that may be public they stay local unless explicitly opted in.
    if [ "${AOC_PUSH_NOTES:-0}" = 1 ]; then
      git push --quiet "$REMOTE_URL" 'refs/notes/*' 2>>"$LOG" \
        || log 'note: authorship notes not pushed'
    else
      log 'authorship notes kept local (AOC_PUSH_NOTES != 1)'
    fi
  fi
fi

# Advisory triage: opt-in (AOC_TRIAGE=1) and silent on any failure. It reports a probability, never
# a verdict, and never changes a label.
triage=''
if [ "${AOC_TRIAGE:-0}" = 1 ] && [ -n "${TYPESAFE_API_KEY:-}" ]; then
  triage=$(node "$HELPERS/jev-triage.mjs" --brief "$WORK/brief.md" --repo "$REPO_ROOT" \
    --base origin/main 2>>"$LOG" || true)
  [ -z "$triage" ] || log "jev: $triage"
fi

pr_body="$WORK/pr-body.md"
{
  printf '## Day %s part %s — agent proposal\n\n' "$day2" "$part"
  printf 'Answers\n\n'
  if [ "$ANSWER_SINK" = file ]; then
    printf 'Age-encrypted in repository contents (%s). The values are deliberately not in this\n' \
      "$answer_file"
    printf 'pull request, so that publishing the repository does not spoil the puzzle.\n\n'
    printf '    age -d -i ~/.age/aoc.key %s\n\n' "$answer_file"
    printf 'Sample parity (safe to publish):\n\n'
    grep -o '(sample: [^)]*)' "$answers_plain" 2>/dev/null || true
    printf '\n'
  elif [ "$ANSWER_SINK" = local ]; then
    printf 'Computed and shown locally; deliberately not published here.\n\n'
  else
    printf 'Not recorded.\n\n'
  fi
  printf 'What changed\n\n```text\n'
  printf '%s\n' "$changed"
  printf '```\n\nVerification\n\n'
  printf -- '- `cabal build all` — pass\n- `cabal test all` — pass\n'
  printf -- '- sample parity — pass for every requested part\n\nRun\n\n'
  printf -- '- model: `%s`  ·  turns: %s  ·  cost: $%s\n' "$PI_MODEL" "$turns" "$cost"
  printf -- '- pi session: `aoc-%s`\n' "$issue"
  if [ -n "$trace_url" ]; then
    printf -- '- langfuse: %s\n' "$trace_url"
  else
    printf -- '- langfuse: not linked (tracing off, or the trace had not landed)\n'
  fi
  printf -- '- real input: %s\n\n' "$([ "$AOC_HAVE_INPUT" = 1 ] && printf 'used' || printf 'not available (no AOC_SESSION)')"
  if [ -n "$triage" ]; then
    printf -- '- jev triage (advisory, not a gate): %s\n\n' "$triage"
  fi
  printf 'Reviewer checklist\n\n'
  printf -- '- [ ] answers pasted into adventofcode.com by me\n'
  printf -- '- [ ] the module haddock explains the approach\n'
} >"$pr_body"

pr_title="Day $day2 part $part (issue #$issue)"
if [ "$dry_run" = 1 ]; then
  log "would create PR: $pr_title"
else
  pr_url=$(gh pr list --head "$branch" --state open --json url --jq '.[0].url // ""')
  if [ -n "$pr_url" ]; then
    gh pr edit "$pr_url" --title "$pr_title" --body-file "$pr_body" >>"$LOG" 2>&1 ||
      fail 'could not update the pull request'
  else
    pr_url=$(gh pr create --draft --base main --head "$branch" \
      --title "$pr_title" --body-file "$pr_body" 2>>"$LOG") ||
      fail 'could not open the pull request'
    gh pr ready "$pr_url" >>"$LOG" 2>&1 || log 'could not mark the PR ready'
  fi
  log "pr: $pr_url"
  label_remove aoc:in-progress || true
  label_add aoc:pr-open
  comment "Pull request: $pr_url"
fi

# --- stage 11: report ------------------------------------------------------------------------
stage 11 report
log "done: day $day part $part, turns=$turns, cost=\$$cost"
if [ "$mode" = local ] && [ -n "$START_BRANCH" ] && [ "$START_BRANCH" != "$branch" ]; then
  # A run works on the day branch; put a local operator back where they started so the next
  # harness edit is not accidentally made on the pull request branch.
  if git switch --quiet "$START_BRANCH" 2>>"$LOG"; then
    log "worktree restored to $START_BRANCH"
  else
    log "worktree left on $branch; \`git switch -\` returns to $START_BRANCH"
  fi
fi
if [ -n "$from_file" ]; then
  log 'fixture run: no GitHub mutations were performed'
fi
