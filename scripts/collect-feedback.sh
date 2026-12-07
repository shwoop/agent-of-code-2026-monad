#!/usr/bin/env bash
# Collect what a human said about an open pull request, for a revise run.
#
# Reads four places, because "review feedback" arrives in all of them:
#   * reviews on the pull request        (approve / request changes / comment)
#   * inline review comments             (attached to a file and line)
#   * comments on the issue              (#N)
#   * comments on the pull request       (#PR — pull requests are issues too, and this is where a
#                                         plain `gh pr comment` lands; missing it means feedback
#                                         silently disappears)
#
# Only feedback newer than the branch's last commit is included: re-reading an addressed comment
# makes the agent redo work and buries the new instruction.
#
# usage: collect-feedback.sh ISSUE PR [--since ISO8601]
set -euo pipefail

issue="${1:?usage: collect-feedback.sh ISSUE PR}"
pr="${2:?usage: collect-feedback.sh ISSUE PR}"
since=''
shift 2
while [ $# -gt 0 ]; do
  case "$1" in
    --since) since="${2:-}"; shift 2 ;;
    *) shift ;;
  esac
done

repo="${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"

# ISO-8601 UTC timestamps compare lexicographically.
newer() {
  [ -z "$since" ] && return 0
  [[ "$1" > "$since" || "$1" == "$since" ]]
}

emit() {
  local label="$1" body="$2"
  [ -n "$body" ] || return 0
  case "$body" in '_No response_') return 0 ;; esac
  printf '### %s\n\n%s\n\n' "$label" "$body"
}

query() {
  local path="$1" filter="$2"
  gh api "$path" --paginate --jq "$filter" 2>/dev/null || true
}

{
  query "repos/$repo/pulls/$pr/reviews" \
    '.[] | "\(.submitted_at // "")\t\(.state)\t\(.user.login)\t\(.body // "")"' |
    while IFS=$'\t' read -r at state user body; do
      newer "$at" || continue
      emit "Review ($state) by $user" "$body"
    done

  query "repos/$repo/pulls/$pr/comments" \
    '.[] | "\(.created_at)\t\(.path)\t\(.user.login)\t\(.body // "")"' |
    while IFS=$'\t' read -r at path user body; do
      newer "$at" || continue
      emit "Inline review comment on $path by $user" "$body"
    done

  for number in "$issue" "$pr"; do
    [ "$number" = "$pr" ] && [ "$number" = "$issue" ] && continue
    url="repos/$repo/issues/$number/comments"
    [ -z "$since" ] || url="$url?since=$since"
    query "$url" \
      '.[] | "\(.created_at)\t\(.user.login)\t\(.body // "")"' |
      while IFS=$'\t' read -r at user body; do
        newer "$at" || continue
        # Skip the harness's own status comments: they are not instructions.
        case "$body" in
          'Claimed by run '*|'Pull request: '*|'Requeued by a human.'*) continue ;;
          'The agent could not produce a pull request'*) continue ;;
        esac
        emit "Comment on #$number by $user" "$body"
      done
  done
} | awk 'BEGIN { blank = 0 } /^$/ { if (blank < 1) print; blank++ ; next } { blank = 0; print }'
