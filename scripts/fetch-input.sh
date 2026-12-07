#!/usr/bin/env bash
# Fetch one day's real input into inputs/, at most once.
#
# The input is personal (the Advent of Code site asks that you do not publish yours) so inputs/ is
# gitignored and this is the only thing that writes there. AoC asks for polite traffic: a single
# request per day, cached forever, no retries.
#
# Degrades quietly. No AOC_SESSION, a 4xx, or an HTML login page all mean "no real input" and exit
# 0: the harness then runs in sample-only mode, which is a normal way to work.
#
# usage: fetch-input.sh DAY
set -euo pipefail

REPO_ROOT="${AOC_REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$REPO_ROOT"

day="${1:-}"
case "$day" in
  ''|*[!0-9]*) printf 'usage: fetch-input.sh DAY (1-25)\n' >&2; exit 2 ;;
esac
day2=$(printf '%02d' "$day")
out="inputs/day$day2.txt"
year="${AOC_YEAR:-2026}"

if [ -s "$out" ]; then
  printf 'cached   %s\n' "$out"
  exit 0
fi

if [ -z "${AOC_SESSION:-}" ]; then
  printf 'skip     %s: AOC_SESSION is not set\n' "$out"
  exit 0
fi

mkdir -p inputs
tmp="$out.part"
url="https://adventofcode.com/$year/day/$day/input"

if ! curl -sS -f --max-time 30 \
    -H "Cookie: session=$AOC_SESSION" \
    -H 'User-Agent: aoc2026-agent (personal use)' \
    "$url" -o "$tmp"; then
  rm -f "$tmp"
  printf 'skip     %s: fetch failed (expired session, or the puzzle is not out yet)\n' "$out"
  exit 0
fi

# A logged-out session returns the HTML login page with a 200, not an error.
if head -c 200 "$tmp" | grep -qi '<html'; then
  rm -f "$tmp"
  printf 'skip     %s: got the login page, AOC_SESSION is stale\n' "$out"
  exit 0
fi

mv "$tmp" "$out"
printf 'fetched  %s (%s lines)\n' "$out" "$(wc -l <"$out" | tr -d ' ')"
