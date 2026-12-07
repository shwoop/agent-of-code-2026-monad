#!/usr/bin/env bash
# Best-effort: find the Langfuse trace a run just produced, and print a UI link.
#
# The plugin creates one trace per user prompt, and we cannot know its id from inside the run, so
# this asks the Langfuse API for the newest observation in this environment since the run started.
# Every failure path prints nothing and exits 0: a missing link must never fail a run that
# otherwise worked.
#
# usage: langfuse-link.sh --since ISO8601 [--environment NAME] [--model NAME]
set -euo pipefail

since=''
environment="${LANGFUSE_TRACING_ENVIRONMENT:-aoc-agent}"
model=''
while [ $# -gt 0 ]; do
  case "$1" in
    --since) since="${2:?}"; shift 2 ;;
    --environment) environment="${2:?}"; shift 2 ;;
    --model) model="${2:?}"; shift 2 ;;
    *) shift ;;
  esac
done

base="${LANGFUSE_BASE_URL:-https://cloud.langfuse.com}"
pk="${LANGFUSE_PUBLIC_KEY:-}"
sk="${LANGFUSE_SECRET_KEY:-}"
[ -n "$pk" ] && [ -n "$sk" ] || exit 0
[ -n "$since" ] || exit 0

api() {
  curl -sS -f --max-time 20 -u "$pk:$sk" "$1" 2>/dev/null
}

project=$(api "$base/api/public/projects" | jq -r '.data[0].id // empty' 2>/dev/null)
[ -n "$project" ] || exit 0

trace=$(api "$base/api/public/v2/observations?limit=100&fromStartTime=$since" |
  jq -r --arg env "$environment" --arg model "$model" '
    [ .data[]?
      | select(.environment == $env)
      | select($model == "" or (.modelId // "" | test($model; "i")) or true)
      | select(.traceId != null)
    ]
    | sort_by(.startTime) | last | .traceId // empty' 2>/dev/null)

[ -n "$trace" ] || exit 0
printf '%s/project/%s/traces/%s\n' "${base%/}" "$project" "$trace"
