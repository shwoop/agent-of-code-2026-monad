# Architecture

How one issue becomes one pull request, where the expensive and risky steps are, and why the gates sit
where they sit. Read this with `scripts/agent-run.sh` open beside it: the stage comments there are the
authoritative version, this is the map.

```mermaid
sequenceDiagram
    autonumber
    actor H as Human
    participant GH as GitHub
    participant WF as agent.yml
    participant R as agent-run.sh
    participant P as pi
    participant M as OpenRouter
    participant LF as Langfuse

    H->>GH: file issue (day, part, statement, sample)
    H->>GH: add label aoc:ready
    GH->>WF: issues.labeled
    WF->>R: ISSUE=N, mode=ci
    R->>GH: claim: -ready, +claimed, +in-progress
    R->>R: 0 parse -> aoc.json, brief.md, fixtures
    R->>R: 2 branch aoc/dayNN-issueN
    R->>R: 3 scaffold module + fixtures
    R->>R: 4 fetch real input (AOC_SESSION, cached)
    R->>P: 6 run with @brief.md
    loop until cabal test is green
        P->>M: prompt + tool results
        M-->>P: completion + usage
        P->>P: edit files / run cabal
        P->>LF: generation and tool spans
    end
    R->>R: 7 gates
    R->>GH: 10 push branch, open PR
    R->>LF: resolve trace link
    R->>GH: labels aoc:pr-open, comment with answers
    H->>GH: review, then merge
    Note over H,GH: the human pastes answers into adventofcode.com
```

## The eleven stages

Each stage is a function-level section in `scripts/agent-run.sh`. `--stage-max N` stops after stage N,
which is how the pipeline is tested without spending money.

| # | Stage | Does | Needs |
|---|---|---|---|
| 0 | parse | Issue body → `aoc.json`, `brief.md`, `sample.txt`, `expected.txt`. Validates day 1–25, part, non-empty statement/input/answers | `gh` read access |
| 1 | guard | Refuses if already claimed/PR'd/done; otherwise claims and comments. Revise runs skip the claim | — |
| 2 | branch | Creates `aoc/dayNN-issueN` from `origin/main`, or reuses it. Revise forces from `origin/<branch>` after finding the PR | clean tree (local) |
| 3 | scaffold | `new-day.sh` creates the module and regenerates the registry and cabal list. Fixtures are copied from the issue when it carried them; otherwise the agent derives them from the statement | — |
| 4 | inputs | `fetch-puzzle.sh` fetches the statement into `$WORK` when the issue has none (hard failure: no statement, no task), then `fetch-input.sh` fetches the real input, cached and best-effort | `AOC_SESSION` |
| 5 | feedback | Revise only: reviewer feedback newer than the branch's last commit, appended to the brief. Refuses to run with nothing to act on | open PR |
| 6 | agent | The pi run. Reads the JSON event stream afterwards to detect provider errors | `OPENROUTER_API_KEY` |
| 7 | verify | `cabal build`, `cabal test`, per-part sample parity, non-empty diff, allowed-file surface | — |
| 8 | answers | Runs the sample (always) and the real input (if present) for each requested part | — |
| 9 | commit | `git add -A` + commit; CI sets the bot author | — |
| 10 | pr | Push, push `refs/notes/*`, create or edit the PR, move labels, comment | push token |
| 11 | report | Cost, trace link, restore the operator's branch (local only) | — |

## The gates, and why each exists

The agent is a language model with a shell. The gates are the only thing between it and `main`.

| Gate | Enforced by | Catches |
|---|---|---|
| Builds | `cabal build all --enable-tests` | Anything that does not compile |
| Sample parity | Each `expected.txt` part re-run through the CLI | "Looks right" solutions; the agent's own summary |
| Exit-code trust | Reads `pi-events.jsonl` for `stopReason: error` | `pi` exiting 0 while every request failed |
| Non-empty diff | `git status --porcelain` | A run that burned tokens and changed nothing |
| File surface | `scripts/allowed-paths.txt` via `check-surface.sh` | Edits to other days, tests, harness, workflows |
| Same allowlist twice | `ci.yml` applies it to the whole day PR | A surface violation introduced after the runner's check |
| Nothing to revise | Stage 5 emptiness check | Spending money on a run with no instruction |

`allowed-paths.txt` is a single file with one entry per permitted path, `{day}` substituted. If a change
genuinely needs a wider surface, that is a deliberate commit to that file, reviewed like any other —
not something a run can do for itself. CI applies it only to `aoc/dayNN-*` branches, which the runner
creates; human tooling PRs can change the harness itself.

## Data flow

```
$WORK = ${AOC_WORK_ROOT:-/tmp/aoc}/<issue>
├── aoc.json            machine-readable task
├── brief.md            exactly what the agent is told (statement, sample, answers, notes)
├── sample.txt          parsed fixture, before it is copied into the repo
├── expected.txt        "PART: ANSWER" lines
├── run.log             every log line, the same text the issue comment quotes on failure
├── pi-events.jsonl     the full agent event stream (turns, tool calls, usage, errors)
├── pi-stderr.log       provider warnings that never reach the stream
├── feedback.md         revise runs: collected reviewer feedback
├── answers.md          per-part sample and real answers
├── pr-body.md          the pull request description
├── helpers/            snapshot of scripts/ taken before any branch switch
└── pi-agent/           CI only: hermetic agent directory (settings, sessions, plugin)
```

Uploaded as the `agent-run-<N>` artifact on failure and success. Langfuse holds the traces; the PR body
carries the link.

## Trust boundaries

Be clear about what is and is not contained, because the agent runs `bash`:

- **The agent has a shell in the checkout** during stage 6, with network access. It can therefore read
  the environment of the step, which includes the provider key. The mitigations are structural rather
  than technical: the repository is public, but nothing a stranger can do starts this job — a label or
  a dispatch needs write access, and no fork pull request reaches it; the only untrusted-ish input is
  the issue body that the owner writes, and the tool allowlist (`read,bash,edit,write,grep,find,ls`)
  keeps web and MCP tools out of its declared surface. The container image (`infra/Dockerfile`) is the
  real boundary, which is also why the job keeps it on the self-hosted runner: that box is on a home
  network, not an ephemeral VM. `ci.yml` stays on GitHub-hosted runners precisely because its
  `pull_request` trigger *is* fork-reachable.
- **The token is per command, never stored.** Checkout uses `persist-credentials: false`, so no
  credentials sit in `.git/config` while the agent has a shell. In CI every fetch and push carries the
  PAT in a one-shot URL built into `REMOTE_URL` from `AOC_PUSH_TOKEN`. A URL is not a remote with
  tracking refs, so `fetch_ref` names the ref to update explicitly
  (`git fetch <url> main:refs/remotes/origin/main`). Removing the stored credentials without moving
  fetch onto that mechanism is exactly how one run died at stage 2 with `exit 128`.
- **`.pi/` configuration loads because we say so.** Print/JSON mode cannot prompt for project trust, so
  the runner passes `--approve`. Without it `.pi/settings.json` and the plugins are silently skipped.
- **The runner is the only writer of git state.** The agent is told not to commit, and cannot make the
  harness commit anything that failed a gate.

## Invariants

1. The script commits, pushes and opens the PR. The agent never does.
2. `pi`'s exit code is not a success signal; the event stream is.
3. Every gate is objective: compile, test, parity, diff, path. No "seems right".
4. Helpers run from a snapshot, so a branch older than the harness still works.
5. Only a human sets `aoc:ready` or `aoc:changes-requested`.
6. Nothing is submitted to adventofcode.com, ever.
7. A failed run keeps `aoc:claimed`; requeueing is a human act.
8. Cost is reported per run, in the log and in the PR body.
9. Tracing is best-effort: a missing trace never fails a run.
10. Triage is advisory: `scripts/jev-triage.mjs` may report a probability, and nothing in the harness
    reads it to decide anything. It is opt-in (`AOC_TRIAGE=1`) and silent when unconfigured.
11. No puzzle text is committed: the statement lives in `$WORK`, fixtures are gitignored, and the only
    puzzle-derived file in the repository is encrypted answers.
12. Answers are ciphertext when a recipient is configured. `answers/dayNN-partP.age` is committed;
    the values reach a human only through `age -d -i ~/.age/aoc.key`. The pull request body carries
    the path, never the number.

## When a stage fails

| Symptom | Meaning | Runbook |
|---|---|---|
| `FAILED: the issue body could not be parsed` | Intake contract drifted from the issue form | Issue form / intake |
| `FAILED: pi timed out after 25m` | Agent looping, usually on `cabal` | "The run hung or timed out" |
| `FAILED: the model returned an error` | Bad model id, no key, or provider 4xx | "The bot's pull request has no build check" |
| `FAILED: the test suite fails` | Real failure; the diff is on the branch | "Re-running an issue" |
| `FAILED: the agent did not change any file` | Nothing to do, or it gave up | "Re-running an issue" |
| `FAILED: ... outside the allowed surface` | Wrong files, or the allowlist needs a deliberate change | "The agent edited a file it must not touch" |
| `FAILED: no reviewer feedback newer than the last commit` | Nothing to act on | "Revising a pull request" |
| `langfuse: not linked` | Tracing off, or the trace had not landed | "Langfuse shows nothing" |
