#!/usr/bin/env bash
# Turn a GitHub issue into a machine-readable task.
#
# Input: the rendered issue body (an issue form renders each field as `### <label>` followed by
# its content). Output: a work directory holding
#   aoc.json      machine-readable task (day, part, issue, url, labels)
#   brief.md      the document the agent reads
#   sample.txt    sample input, fences stripped
#   expected.txt  `PART: ANSWER` lines
#
# This script never touches the repository. Applying the fixtures to test/days/ is stage 3 of
# agent-run.sh, so `--from-file` can validate a pasted issue without side effects.
#
# usage: parse-issue.sh ISSUE [--work DIR] [--from-file FILE]
#        parse-issue.sh --from-file FILE --issue N
set -euo pipefail

# Field labels from .github/ISSUE_TEMPLATE/day.yml. Change them in both places or neither.
LBL_DAY='Day'
LBL_PART='Part'
LBL_URL='Puzzle URL'
LBL_STATEMENT='Puzzle statement'
LBL_SAMPLE_INPUT='Sample input'
LBL_SAMPLE_ANSWERS='Sample answers'
LBL_NOTES='Notes for the agent'

usage() {
  sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
}

die() {
  printf 'parse-issue: %s\n' "$*" >&2
  exit 2
}

issue=''
work=''
from_file=''
while [ $# -gt 0 ]; do
  case "$1" in
    --work) work="${2:?--work needs a directory}"; shift 2 ;;
    --from-file) from_file="${2:?--from-file needs a path}"; shift 2 ;;
    --issue) issue="${2:?--issue needs a number}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*) die "unknown option: $1" ;;
    *) issue="$1"; shift ;;
  esac
done

if [ -n "$from_file" ]; then
  [ -r "$from_file" ] || die "cannot read $from_file"
  [ -n "$issue" ] || issue=0
  title="${AOC_TITLE:-fixture}"
  labels="${AOC_LABELS:-aoc:new}"
  url="${AOC_URL:-}"
  body_file="$from_file"
else
  [ -n "$issue" ] || die 'usage: parse-issue.sh ISSUE [--work DIR] [--from-file FILE]'
  json=$(gh issue view "$issue" --json body,title,number,labels,url) ||
    die "cannot read issue #$issue (is gh authenticated?)"
  title=$(printf '%s' "$json" | jq -r '.title // ""')
  url=$(printf '%s' "$json" | jq -r '.url // ""')
  labels=$(printf '%s' "$json" | jq -r '[.labels[].name] | join(" ")')
  body_file=$(mktemp)
  printf '%s\n' "$json" | jq -r '.body // ""' >"$body_file"
  trap 'rm -f "$body_file"' EXIT
fi

[ -n "$work" ] || work="${AOC_WORK:-/tmp/aoc}/$issue"
mkdir -p "$work"

# --- section extraction ---------------------------------------------------------------------
# Everything between a `### <label>` heading and the next `### ` heading.
section() {
  awk -v want="$1" '
    /^### / {
      heading = substr($0, 5)
      sub(/[[:space:]]+$/, "", heading)
      in_section = (heading == want)
      next
    }
    in_section { print }
  ' "$body_file"
}

# Trim leading and trailing blank lines, normalise CRLF.
trim() {
  awk '
    { sub(/\r$/, "") }
    /^[[:space:]]*$/ { if (started) blanks = blanks "\n"; next }
    { started = 1; printf "%s", blanks; blanks = ""; print }
  '
}

# Drop the code fence GitHub adds around `render: text` fields.
strip_fence() {
  awk '
    /^[[:space:]]*```/ { next }
    { sub(/\r$/, ""); print }
  ' | trim
}

no_response() {
  case "$(printf '%s' "$1" | tr -d '[:space:]')" in
    ''|'_Noresponse_'|'_noresponse_') return 0 ;;
    *) return 1 ;;
  esac
}

day_raw=$(section "$LBL_DAY" | trim)
part_raw=$(section "$LBL_PART" | trim)
statement=$(section "$LBL_STATEMENT" | trim)
sample_input=$(section "$LBL_SAMPLE_INPUT" | strip_fence)
answers_raw=$(section "$LBL_SAMPLE_ANSWERS" | trim)
notes=$(section "$LBL_NOTES" | trim)
page_url=$(section "$LBL_URL" | trim)
# An optional field left blank renders as "_No response_"; treat it as absent.
if no_response "$page_url"; then
  page_url=''
fi

[ -n "$(printf '%s' "$day_raw" | tr -d '[:space:]')" ] ||
  die "missing '### $LBL_DAY' section — was this issue created from the day template?"
[ -n "$(printf '%s' "$part_raw" | tr -d '[:space:]')" ] ||
  die "missing '### $LBL_PART' section"

day=$(printf '%s' "$day_raw" | head -n1 | tr -dc '0-9')
case "$day" in
  ''|*[!0-9]*) die "day must be a number 1-25, got: $(printf '%s' "$day_raw" | head -n1)" ;;
esac
if [ "$day" -lt 1 ] || [ "$day" -gt 25 ]; then
  die "day must be 1-25, got $day"
fi
day2=$(printf '%02d' "$day")

part=$(printf '%s' "$part_raw" | head -n1 | tr -d '[:space:]')
case "$part" in
  1|2|both) ;;
  *) die "part must be 1, 2 or both, got: $part" ;;
esac

# Both inputs are optional now. A redacted issue carries only day, part and notes: the statement is
# fetched at run time (scripts/fetch-puzzle.sh) and the sample is derived from it by the agent, so
# that no puzzle text is ever committed. Old issues that paste both still work unchanged.
has_statement=1
if no_response "$statement"; then
  has_statement=0
  statement=''
fi

has_fixtures=1
input_present=1
answers_present=1
[ -n "$sample_input" ] || input_present=0
no_response "$answers_raw" && answers_present=0
if [ "$input_present" != "$answers_present" ]; then
  die 'sample input and sample answers must both be present, or both absent'
fi
if [ "$input_present" = 0 ]; then
  has_fixtures=0
  sample_input=''
  answers_raw=''
fi

expected_file="$work/expected.txt"
: >"$expected_file"

# Canonicalise the answers, and insist that every requested part has one.
if [ "$has_fixtures" = 1 ]; then
# Two accepted forms. `PART: ANSWER` always works. A bare value is accepted when the issue asks for
# exactly one part, because pasting the answer without a prefix is what a human actually does.
printf '%s\n' "$answers_raw" |
  awk -v want="$part" -F: '
    /^[[:space:]]*$/ { next }
    NF == 1 {
      answer = $1
      sub(/^[[:space:]]+/, "", answer); sub(/[[:space:]]+$/, "", answer)
      if (want != "1" && want != "2") {
        printf "sample answers: %s is ambiguous for part both; use `1: ...` and `2: ...`\n", answer > "/dev/stderr"
        bad = 1
        next
      }
      if (answer == "") {
        printf "sample answers: empty answer\n" > "/dev/stderr"
        bad = 1
        next
      }
      print want ": " answer
      next
    }
    {
      part = $1; answer = $2
      gsub(/[[:space:]]/, "", part)
      sub(/^[[:space:]]+/, "", answer); sub(/[[:space:]]+$/, "", answer)
      if (part != "1" && part != "2") {
        printf "sample answers: line %d has no numeric part: %s\n", NR, $0 > "/dev/stderr"
        bad = 1
        next
      }
      if (answer == "") {
        printf "sample answers: part %s has no answer\n", part > "/dev/stderr"
        bad = 1
        next
      }
      print part ": " answer
    }
    END { exit (bad ? 1 : 0) }
  ' >>"$expected_file" || die 'sample answers are malformed; expected `PART: ANSWER` lines'

case "$part" in
  1|2) grep -q "^$part: " "$expected_file" ||
    die "part is $part but sample answers has no `$part: ...` line" ;;
  both)
    if ! grep -q '^1: ' "$expected_file" || ! grep -q '^2: ' "$expected_file"; then
      die 'part is both but sample answers is missing part 1 or part 2'
    fi
    ;;
esac
fi

sample_file="$work/sample.txt"
if [ "$has_fixtures" = 1 ]; then
  printf '%s\n' "$sample_input" >"$sample_file"
else
  : >"$sample_file"
fi

# --- outputs --------------------------------------------------------------------------------
fixture_dir="test/days/day$day2"
labels_json=$(printf '%s' "$labels" | tr ' ' '\n' | grep -v '^$' | jq -R . | jq -sc .)

jq -n \
  --argjson day "$day" \
  --arg part "$part" \
  --argjson issue "${issue:-0}" \
  --arg url "$url" \
  --arg page "$page_url" \
  --arg title "$title" \
  --argjson labels "$labels_json" \
  --arg fixture "$fixture_dir" \
  --argjson has_statement "$has_statement" \
  --argjson has_fixtures "$has_fixtures" \
  --arg work "$work" \
  '{
    day: $day,
    part: $part,
    issue: $issue,
    url: $url,
    puzzle_page: $page,
    title: $title,
    labels: $labels,
    fixture_dir: $fixture,
    has_statement: ($has_statement == 1),
    has_fixtures: ($has_fixtures == 1),
    work: $work
  }' >"$work/aoc.json"

{
  printf '# Day %s part %s\n\n' "$day2" "$part"
  printf -- '- issue: #%s\n' "${issue:-0}"
  [ -n "$url" ] && printf -- '- issue url: %s\n' "$url"
  [ -n "$page_url" ] && printf -- '- puzzle page: %s\n' "$page_url"
  printf -- '- fixture directory: `%s`\n' "$fixture_dir"
  printf -- '- sample input: `%s/sample.txt`\n' "$fixture_dir"
  printf -- '- expected answers: `%s/expected.txt`\n\n' "$fixture_dir"
  cat <<'EOF'
## Definition of done

1. `cabal build all` and `cabal test all` are green.
2. `src/Aoc/Days/DayNN.hs` implements `part1` (and `part2` when this issue asks for it), and is
   registered in `src/Aoc/Days.hs`.
3. The module has a haddock header explaining the algorithm in 3-6 lines.
4. Only files named in `.pi/AGENTS.md` were touched.
5. Do not commit, push, or contact adventofcode.com. The harness does the git work.

EOF
  if [ "$has_statement" = 1 ]; then
    printf '## Puzzle statement\n\n%s\n\n' "$statement"
  else
    printf '## Puzzle statement\n\n'
    printf 'Fetched at run time from adventofcode.com and appended below this brief as\n'
    printf '`## Statement (fetched)`. No puzzle text is stored in this repository.\n\n'
  fi
  if [ "$has_fixtures" = 1 ]; then
    printf '## Sample input\n\n```text\n%s\n```\n\n' "$sample_input"
    printf '## Sample answers\n\n```text\n%s\n```\n\n' "$(cat "$expected_file")"
  else
    printf '## Sample fixtures: not provided\n\n'
    printf 'Read the example input and its stated answer out of the statement, then write:\n\n'
    printf '    %s/sample.txt\n' "$fixture_dir"
    printf '    %s/expected.txt    (`PART: ANSWER` lines)\n\n' "$fixture_dir"
    printf 'Both are gitignored: they exist to drive the tests and are never committed.\n'
    printf 'If the statement gives no example answer for a part, say so in the pull request\n'
    printf 'body instead of inventing one.\n\n'
  fi
  if ! no_response "$notes"; then
    printf '## Notes from the reviewer\n\n%s\n\n' "$notes"
  fi
} >"$work/brief.md"

printf '%s\n' "$work"
