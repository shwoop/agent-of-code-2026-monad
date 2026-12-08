#!/usr/bin/env bash
# Resolve the model for one issue from an optional `model:<id>` label.
#
# Input:  <aoc.json> <default-model>
# Output: the selected OpenRouter model id on stdout
#
# The label is a human-set, issue-scoped override. There is deliberately no
# escalation tier: one explicit model label, or the configured default.
set -euo pipefail

if [ $# -ne 2 ]; then
  printf 'usage: select-model.sh ISSUE_JSON DEFAULT_MODEL\n' >&2
  exit 2
fi

issue_json="$1"
default_model="$2"

model_count=$(jq -r '[.labels[]? | select(startswith("model:"))] | length' "$issue_json")
case "$model_count" in
  0)
    printf '%s\n' "$default_model"
    exit 0
    ;;
  1) ;;
  *)
    models=$(jq -r '[.labels[]? | select(startswith("model:"))] | join(", ")' "$issue_json")
    printf 'select-model: more than one model label: %s\n' "$models" >&2
    exit 2
    ;;
esac

model=$(jq -r '[.labels[]? | select(startswith("model:")) | ltrimstr("model:")] | .[0]' "$issue_json")

case "$model" in
  '') printf 'select-model: model label has an empty model id\n' >&2; exit 2 ;;
esac
case "$model" in
  *[[:space:]]*) printf 'select-model: model id contains whitespace: %s\n' "$model" >&2; exit 2 ;;
esac
case "$model" in
  -*) printf 'select-model: model id has a leading dash: %s\n' "$model" >&2; exit 2 ;;
esac
case "$model" in
  */*) ;;
  *) printf 'select-model: model id must be in author/model form: %s\n' "$model" >&2; exit 2 ;;
esac
case "$model" in
  *[!A-Za-z0-9._/:+@-]*)
    printf 'select-model: model id contains unsupported characters: %s\n' "$model" >&2
    exit 2
    ;;
esac

printf '%s\n' "$model"
