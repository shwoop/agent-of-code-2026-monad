#!/usr/bin/env bash
# Collect what a human said about an open pull request, for a revise run.
#
# Only feedback newer than the branch's last commit is included: re-reading a comment that has
# already been addressed makes the agent redo work and buries the new instruction.
#
# usage: collect-feedback.sh ISSUE PR_NUMBER [--since ISO8601]
set -euo pipefail

issue="${1:?usage: collect-feedback.sh ISSUE PR}"
pr="${2:?usage: collect-feedback.sh ISSUE PR}"
since=''
while [ $# -gt 2 ]; do
  case "${3:-}" in
    --since) since="${4:-}"; shift 2 ;;
    *) shift ;;
  esac
done

repo="${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"
api_since=''
[ -z "$since" ] || api_since="&since=$since"

emit() {
  local label="$1" body="$2"
  [ -n "$body" ] || return 0
  case "$body" in '_No response_') return 0 ;; esac
  printf '### %s\n\n%s\n\n' "$label" "$body"
}

{
  gh api "repos/$repo/pulls/$pr/reviews" --paginate \
    --jq '.[] | "\(.user.login)\t\(.state)\t\(.submitted_at)\t\(.body)"' 2>/dev/null |
    while IFS=$'\t' read -r user state at body; do
      emit "Review ($state) by $user" "$body"
    done

  gh api "repos/$repo/pulls/$pr/comments" --paginate \
    --jq '.[] | "\(.user.login)\t\(.path)\t\(.created_at)\t\(.body)"' 2>/dev/null |
    while IFS=$'\t' read -r user path at body; do
      emit "Review comment on $path by $user" "$body"
    done

  gh api "repos/$repo/issues/$issue/comments$([ -n "$api_since" ] && printf '?%s' "${api_since#&}")" \
    --paginate --jq '.[] | "\(.user.login)\t\(.created_at)\t\(.body)"' 2>/dev/null |
    while IFS=$'\t' read -r user at body; do
      # Skip the harness's own run comments: they are status, not instructions.
      case "$body" in
        'Claimed by run '*|'Pull request: '*|'Requeued by a human.'*) continue ;;
        'The agent could not produce a pull request'*) continue ;;
      esac
      emit "Issue comment by $user" "$body"
    done
} | awk 'BEGIN { blank = 0 } /^$/ { if (blank < 1) print; blank++ ; next } { blank = 0; print }'
