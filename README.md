# agent-of-code-2026-monad

An agent solves [Advent of Code 2026](https://adventofcode.com/2026) in Haskell, one GitHub issue at a
time. File an issue with a puzzle, add a label, review the pull request it opens.

The point is the harness, not the puzzles: a small Pi-agent pipeline that turns a structured issue into
a tested, attributed, traced pull request — and refuses to merge anything on its own.

```mermaid
flowchart LR
    A["Issue form<br/>day, part, statement<br/>sample in, answers"] -->|"you add<br/>aoc:ready"| B
    B["agent.yml<br/>claims the issue"] --> C["agent-run.sh<br/>11 stages"]
    C --> D["pi + OpenRouter<br/>edits, runs cabal"]
    D -->|"cabal test green<br/>diff in scope"| E["commit, push,<br/>open PR"]
    E --> F["You review"]
    F -->|"aoc:changes-requested"| D
    F -->|"merge"| G["aoc:done"]
    D -.->|"traces"| L["Langfuse"]
    E -.->|"attribution"| M["git-ai"]
```

Three properties are deliberate, and each costs something:

- **The harness commits, never the agent.** The agent edits files and runs `cabal`; the runner verifies,
  commits, pushes and opens the PR. An agent that cannot commit cannot rewrite history.
- **A green test is the only signal we trust.** Not the agent's summary, not its exit code.
- **Answers are never submitted to adventofcode.com.** They are printed into the PR body for a human.

## Quick start

```bash
cabal build all && cabal test all                # the whole project, sample-driven
cabal -v0 run aoc2026 -- 1 1 test/days/day01/sample.txt   # one part, one file

scripts/agent-run.sh 3 local                     # solve issue #3 on this machine
scripts/agent-run.sh 3 local --revise            # address review feedback on its PR
scripts/agent-run.sh 7 local --dry-run --stage-max 4      # exercise intake, spend nothing
```

On GitHub the same script runs from `agent.yml`; the only difference is a hermetic agent directory and
credentials from secrets. `docs/GITHUB_SETUP.md` has the secrets, the bot PAT and branch protection.

## The label state machine

Labels are the lock and the log. Only a human-set `aoc:ready` starts a fresh solve. A
`model:<id>` label is an annotation that can re-dispatch an issue already carrying `aoc:ready`
or `aoc:changes-requested`.

```mermaid
stateDiagram-v2
    [*] --> New: issue form
    New --> Ready: human adds aoc:ready
    Ready --> Claimed: runner claims
    Claimed --> InProgress: run starts
    InProgress --> PrOpen: cabal test green
    InProgress --> Failed: any gate fails
    Failed --> Ready: scripts/requeue-issue.sh
    PrOpen --> InProgress: aoc:changes-requested
    PrOpen --> Done: human merges
    Done --> [*]
```

A failed run deliberately keeps `aoc:claimed`: money must not be spent twice without a human reading
the log first.

### Choosing a model

Add a label named `model:<openrouter-id>` to select the model for one issue:

```bash
gh issue edit 16 --add-label 'model:z-ai/glm-5.3-flash'
```

The runner passes the part after `model:` to `pi --model` with `--provider openrouter`. Remove an old
model label before adding a new one; two `model:*` labels fail the run before any tokens are spent.
There is no separate hard-model tier.

## Shape of the code

| Path | What it is |
|---|---|
| `src/Aoc/Day.hs` | The day contract: `Day { dayNumber, dayPart1, dayPart2 :: Text -> Answer }` |
| `src/Aoc/Days/DayNN.hs` | One module per day; `src/Aoc/Days.hs` is generated from the directory |
| `test/days/dayNN/` | `sample.txt` and `expected.txt`, derived from the statement at run time and **gitignored** |
| `test/Spec.hs` | Data-driven: every fixture directory is a test, no per-day test code |
| `app/Main.hs` | `aoc2026 DAY PART [FILE]`, stdin when no file |
| `scripts/agent-run.sh` | The one entrypoint: 11 stages, local and CI |
| `scripts/select-model.sh` | Resolves the optional `model:<id>` issue label |
| `.pi/AGENTS.md` | The brief the agent works from — the highest-leverage file here |
| `inputs/` | Real inputs, gitignored, fetched once per day at run time |

## Docs

| Document | Read it when |
|---|---|
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | You want to know how a run actually works, and why the gates are where they are |
| [`docs/PI-RUNNER.md`](docs/PI-RUNNER.md) | You are changing the agent invocation, or debugging one |
| [`docs/PLAN.md`](docs/PLAN.md) | You want the reasoning, the alternatives, and the risks |
| [`docs/IMPLEMENTATION.md`](docs/IMPLEMENTATION.md) | You want the ordered work tracker and what is verified |
| [`docs/GITHUB_SETUP.md`](docs/GITHUB_SETUP.md) | You are setting secrets, a PAT, or branch protection |
| [`docs/runbook.md`](docs/runbook.md) | Something failed and you want the fix |
| [`docs/runs/`](docs/runs/) | You want the evidence: what a real run looked like |

## House rules

1. A new day is `scripts/new-day.sh NN`, then a module and its fixtures. Never hand-edit
   `src/Aoc/Days.hs` — it is generated, and `test/RegistrySpec.hs` checks it against the directory.
2. `cabal test all` is green before anything is committed.
3. If the agent gets something wrong twice, fix `.pi/AGENTS.md`, not the diff.
4. One issue is one day and part. Small diffs stay reviewable; that is the whole design.

## A note on Advent of Code's rules

AoC asks that puzzle text and personal inputs are not published, and states plainly that it is not
intended as an exercise for AI. The design takes the first part seriously:

- the issue carries **day, part and notes** — not the statement. The runner fetches the statement with
  the session cookie and keeps it in a temporary directory, so no puzzle text is committed;
- sample fixtures are derived from that statement at run time and are **gitignored**;
- answers are committed **age-encrypted** (`answers/dayNN-partP.age`), so a pull request never prints
  one;
- your real input is never committed, only read by the CLI during a run.

The trade-off is that a fresh clone has no sample fixtures, so `cabal test` there checks structure
rather than puzzle answers. It is a harness for one person's hobby project, with a human reviewing and
submitting every answer.
