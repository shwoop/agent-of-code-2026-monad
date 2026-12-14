# Runbook

What to do when something goes wrong. Every entry is a real failure mode from `docs/IMPLEMENTATION.md`
or one this harness creates by design; each says what you will see, what it means, and the fix.

## First: where the evidence is

- **The issue comment** is the summary: the failing stage, the last 40 lines of the log, or a pull
  request link.
- **The run artifact** (`agent-run-<N>`) holds `run.log`, `pi-events.jsonl` (the full agent event
  stream), `brief.md` (what the agent was told) and `pr-body.md`.
- **Langfuse** holds the trace whose link is in the pull request body. Traces are tagged
  `environment=aoc-agent` (or `ci`), so filter on that plus the time window.

## A run failed at stage 2 with `git fetch ... (exit 128)`

Git has no credentials. The checkout stores none on purpose (`persist-credentials: false`), so every
fetch and push must carry the token in a one-shot URL built from `AOC_PUSH_TOKEN`. This happened once,
when the token was removed from `.git/config` but the fetch was left pointing at bare `origin`.

Check, in order: `AOC_PUSH_TOKEN` is set (without it the workflows fall back to `github.token`, which
cannot push a branch); `GITHUB_REPOSITORY` is set; the PAT still has contents write. Then requeue.

## The run never started: the job sits in `Queued`

The agent job runs on the self-hosted runner (`docs/GITHUB_SETUP.md`, step 8), not on a hosted VM, so a
queued job means the runner is offline or has lost its `aoc-agent` label. Nothing is commented on the
issue and no artifact appears — `Queued` on the run page is the only signal, and it is not a failure.

```bash
gh api repos/:owner/:repo/actions/runners -q '.runners[]|[.name,.status,.busy]|@tsv'
```

`online` with `busy=true` and no visible run is a previous container still going (`docker ps` on the
host). `offline` is the runner service: `cd ~/actions-runner-aoc && sudo ./svc.sh status`, then
`sudo ./svc.sh start`. `online` with `busy=false` and the job still queued means it is behind another
issue's run, which is expected with one runner instance. Once the runner is back:

```bash
scripts/requeue-issue.sh <N>
gh issue edit <N> --add-label aoc:ready
```

## The run hung or timed out

You will see: `FAILED: pi timed out after 25m`, or the job killed at 45 minutes.

1. Read `pi-events.jsonl`: the last `tool_execution_start` names what it was doing.
2. A `cabal build` that never finishes usually means the solver is downloading a huge dependency.
   Check whether the agent edited `aoc2026.cabal`, and revert that file if so.
3. The agent is instructed to give up after two failed attempts at the same test. If it did not,
   the brief's "When you are stuck" section needs sharpening. Fix the brief, not the diff.

## `AOC_SESSION` is stale, or the input fetch 429s

You will see: `skip inputs/day07.txt: got the login page, AOC_SESSION is stale`, or the puzzle is not
released yet.

This is not a failure. The run continues in sample-only mode and the pull request says
`real answers: not computed`. To fix: refresh the cookie in the browser, `gh secret set AOC_SESSION`,
requeue. Never fetch the input twice for the same day: `fetch-input.sh` caches on purpose, because
AoC asks for polite traffic.

## A run retried on the fallback model

You will see: `model …:floor returned an error (…400…); retrying once on deepseek/…-1017`.

That is `:floor` routing to an upstream that rejected the request. The retry is deliberate, costs a
fraction of a cent, and only fires for provider errors. If it happens often, either drop `:floor` from
`PI_MODEL` or pin a provider: the saving is real, but so is the flakiness of the cheapest endpoint.

## The agent edited a file it must not touch

You will see: `FAILED: the agent touched files outside the allowed surface`, or in `ci.yml`,
`check-surface: these paths are outside the allowed set`.

`scripts/allowed-paths.txt` is the single definition. If the change was legitimate (a new dependency,
say), the runner allows `aoc2026.cabal` already; anything else means either the agent went wrong or
the allowlist needs widening. Widening it is a deliberate commit, not something to do mid-run.

In CI the check applies only to agent day pull requests, whose head branch is `aoc/dayNN-*`;
`scripts/is-day-branch.sh` decides this. A human tooling PR can change the harness itself, so the day
allowlist is not applied to it.

## `cabal` cannot resolve, or the build takes ten minutes in CI

You will see: the Build step sitting in `Resolving dependencies`, or `Could not resolve dependencies`.

The store cache key is derived from the cabal files. Changing them invalidates it once; that is the
slow run, and the next one is fast. If it happens on every run, the key expression in `ci.yml` and
`agent.yml` has drifted from the file list — they must stay identical.

## The bot's pull request has no `build` check

You will see: a PR that cannot merge, with only the agent job's own run.

Cause: the PR was opened with `GITHUB_TOKEN`, and GitHub does not run workflows for events caused by
that token. Set `AOC_BOT_TOKEN` (see `docs/GITHUB_SETUP.md`). The fallback exists so a fresh clone
still works; it just cannot get checks on its own PRs.

## The statement could not be fetched

You will see: `FAILED: no statement in the issue and fetch-puzzle.sh could not fetch one`, or
`fetch-puzzle: no <article> in the response -- usually a stale AOC_SESSION`.

The statement is fetched at run time so it is never committed, which makes `AOC_SESSION` load-bearing:
without it there is no task. Refresh the cookie (`gh secret set AOC_SESSION`) and requeue. There is
deliberately no "paste the statement" escape hatch — that would put puzzle text on a public surface,
which is the thing this design exists to avoid.

## The answers are not in the pull request

That is the encrypted-answers mode (`AOC_ANSWER_RECIPIENT` is set). The values are in
`answers/dayNN-partP.age` on the branch:

```bash
git pull && age -d -i ~/.age/aoc.key answers/day01-part1.age
```

If the key is lost, the answers are not recoverable — but they are cheap to reproduce: requeue the
issue and the same run recomputes them (about a cent). Do not commit the private key to recover it.

There is deliberately no way to make a pull request print the answer. Unsetting the variable does not
do it either: a CI run then fails, and a local run prints the value to your terminal only.

## Langfuse shows nothing

You will see: `langfuse: not linked (tracing off, or the trace had not landed)` in the PR body.

1. Were the keys present? The log says `langfuse: tracing off (no keys, or AOC_TRACE=0)` or
   `langfuse: plugin install failed, continuing untraced`.
2. A failed install is deliberately non-fatal: re-run to pick up the trace, or accept the gap. The
   run is not affected.

## git-ai shows no AI authorship on a merged PR

You will see: `git-ai log` on the merge commit reporting 0% AI.

1. Notes are not pushed by a plain `git push`. The runner pushes `refs/notes/*`; check the log for
   `note: authorship notes not pushed`.
2. `.github/workflows/git-ai.yaml` reconciles authorship on PR synchronize/merge. If it failed, the
   commit still exists — re-running that workflow is safe.
3. Fresh clone: `git fetch origin 'refs/notes/*:refs/notes/*'` before blaming.

## Re-running an issue

A failed run leaves `aoc:claimed` on purpose: money must not be spent twice without a human looking.

```bash
scripts/requeue-issue.sh <N>          # clears claim/failed labels, leaves a comment
gh issue edit <N> --add-label aoc:ready
```

To start from a clean branch: `git push origin --delete aoc/day07-issue1`.

## Revising a pull request

Comment on the **pull request** (not the issue), then:

```bash
gh issue edit <N> --add-label aoc:changes-requested
```

Only feedback newer than the branch's last commit is collected, so an addressed comment is not
re-sent. With nothing new, the run refuses before spending — `AOC_REVISE_ANYWAY=1` overrides.

Without touching labels:

```bash
gh workflow run agent.yml -f issue=<N> -f revise=true
```

## The Actions list has several runs for the same issue

Expected, and harmless. `issues: labeled` fires for every label, and GitHub creates a workflow run
before any `if:` is evaluated, so toggling a label a few times leaves a few runs. Only one can do work:

- the concurrency group allows one running and one pending run per issue, so the rest are **cancelled
  before a job is even created** (no runner, no tokens);
- a run that does start re-reads the labels and exits at the guard if the issue is already claimed, has
  a PR, or is done.

Prefer `gh workflow run agent.yml -f issue=<N>` over re-adding `aoc:ready` when you just want to
re-trigger: it creates exactly one run.

## A local run left me on the day branch

It should not any more: a successful local run switches back. If it failed, it stays on the branch so
you can inspect, which is the point. `git switch -` returns.

## The harness changed but my PR branch is older

Expected, and handled: helpers run from a snapshot taken before any branch switch. If you *want* the
branch current, merge `main` into it and requeue.

## Costs look wrong

The cost in the PR body is the sum of `usage.cost.total` over assistant messages in
`pi-events.jsonl`, rounded to six decimals. Langfuse reports the same per generation; a large
disagreement means a retried request that never reached an assistant message.
