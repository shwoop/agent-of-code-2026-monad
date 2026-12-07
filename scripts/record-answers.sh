#!/usr/bin/env bash
# Encrypt this run's answers into answers/dayNN-partP.age.
#
# The values are read from stdin so they never appear in a process argument list (visible in `ps`)
# or in the workflow log. Only the ciphertext is committed, which is what makes a public repository
# viable: the answer is recoverable by whoever holds the private key, and by nobody else.
#
# usage: record-answers.sh DAY PART < answers.txt
# env:   AOC_ANSWER_RECIPIENT  age public key (age1...). Required.
#
# Prints the path it wrote. Exits 2 with a message on stderr when it cannot encrypt, so the caller
# can fall back to putting the answers in the pull request.
set -euo pipefail

REPO_ROOT="${AOC_REPO_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$REPO_ROOT"

day="${1:-}"
part="${2:-}"
case "$day" in
  ''|*[!0-9]*) printf 'usage: record-answers.sh DAY PART < answers.txt\n' >&2; exit 2 ;;
esac
case "$part" in
  1|2|both) ;;
  *) printf 'record-answers: part must be 1, 2 or both, got %s\n' "$part" >&2; exit 2 ;;
esac

recipient="${AOC_ANSWER_RECIPIENT:-}"
if [ -z "$recipient" ]; then
  printf 'record-answers: AOC_ANSWER_RECIPIENT is not set\n' >&2
  exit 2
fi
if ! command -v age >/dev/null 2>&1; then
  printf 'record-answers: age is not installed\n' >&2
  exit 2
fi

staged=$(mktemp)
trap 'rm -f "$staged"' EXIT
cat >"$staged"
if [ ! -s "$staged" ]; then
  printf 'record-answers: no answers on stdin\n' >&2
  exit 2
fi

day2=$(printf '%02d' "$day")
out="answers/day$day2-part$part.age"
mkdir -p answers
if ! age --recipient "$recipient" --output "$out" "$staged" 2>/dev/null; then
  printf 'record-answers: age failed\n' >&2
  exit 2
fi

printf '%s\n' "$out"
