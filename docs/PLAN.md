# agent-of-code-2026-monad — Plan

Goal: **one GitHub issue per AoC 2026 puzzle in, one reviewable Haskell pull request out** — driven by a
bespoke Pi agent harness, executed on GitHub Actions or on the local machine, traced in Langfuse and
attributed with git-ai.

Status: **built.** M0–M7 are implemented and verified as far as the repository can verify itself;
five items need credentials that only the owner can add. See the progress table at the end of
[`IMPLEMENTATION.md`](./IMPLEMENTATION.md) for exactly what is proven and what is blocked.

Companion document: [`IMPLEMENTATION.md`](./IMPLEMENTATION.md) — the ordered, verifiable work tracker for this
plan. This file is the strategy; that file is the checklist.

---

## 0. Decisions at a glance

| # | Decision | Recommendation | Why |
|---|---|---|---|
| D1 | Repo visibility | **Private** | AoC's About page asks that you not publish puzzle text or your inputs. The issue body, the sample fixtures, and the puzzle transcripts all contain puzzle text. Private keeps that request satisfied. |
| D2 | Does the agent submit answers to adventofcode.com | **No. Never.** Answers are printed into the PR body; the human submits | Wrong answers trigger a submission cooldown, and the runner would need your session cookie on a public-ish surface. Review-by-human is the whole point of the loop. |
| D3 | Primary execution venue | **Same script, both places** — `scripts/agent-run.sh` is the only entrypoint; CI calls it, you call it | Local iteration when a day is hard, CI when you're away. No two implementations to keep in sync. |
| D4 | One model or a ladder | **One default + one escalation label** (`aoc:hard` swaps `PI_MODEL`) | CI runs are cold-cache, so there is no cache economics to exploit inside a run. Per-issue model choice beats mid-run switching. |
| D5 | Scope of the agent | **One issue = one day/part = one PR.** No multi-day batches | Keeps diffs reviewable and language modules conflict-free. |
| D6 | Sandbox | CI job container + tool allowlist; local runs uninstrumented | Pi has no built-in sandbox; the runner gives the agent `bash`, so the boundary matters. |

## 1. Non-goals

- Not a general-purpose AoC framework. 25 days, one language, one person.
- No external hosting, no server, no queue. GitHub Actions runners + your laptop are the compute.
- No automatic puzzle-text scraping. The issue body is the canonical task description (automate later,
  as you said).
- No leaderboard chasing, no timing optimization. This is a build-the-harness project that happens to
  produce Haskell solutions.

---

## 2. End-to-end flow

```text
   ┌──────────────┐   "aoc:ready"    ┌──────────────────────────────┐
   │  Issue form  │ ───────────────▶ │ aoc-agent.yml (GH Actions)   │
   │ day/part/    │   label added    │  · claim issue (labels)      │
   │ puzzle text/ │                  │  · branch aoc/day07-part2    │
   │ sample in+out│                  │  · fetch input (AOC_SESSION) │
   └──────────────┘                  │  · scripts/agent-run.sh      │
                                     └──────────────┬───────────────┘
                                                    │ pi --print
                                                    ▼
                         ┌────────────────────────────────────────────┐
                         │ Pi (OpenRouter) + .pi/AGENTS.md            │
                         │  loop: write module → cabal test → fix     │
                         │  traces → Langfuse (OTLP)                  │
                         │  authors → git-ai notes                    │
                         └──────────────────┬─────────────────────────┘
                                            │ cabal test green + diff exists
                                            ▼
                         ┌────────────────────────────────────────────┐
                         │ commit → push → `gh pr create`             │
                         │ PR body: answers, commands run, cost,      │
                         │          Langfuse trace URL                │
                         │ issue → aoc:pr-open                        │
                         └──────────────────┬─────────────────────────┘
                                            ▼
                                   You review. Merge, or label
                                   `aoc:changes-requested` → revise run
                                   reuses the same session (`--continue`).
```

Two code paths only: **the runner script** and **the pi agent**. Everything else is labels.

---

## 3. Source project structure (the simple part)

One Cabal package, no library consumers, no TH, no codegen.

```text
.
├── cabal.project                     -- packages: .
├── aoc2026.cabal                     -- library + executable + test-suite
├── app/
│   └── Main.hs                       -- CLI: aoc2026 <day> <part> [file]  (default: stdin)
├── src/
│   ├── Aoc/Input.hs                  -- Text helpers: lines, groups, digits, grid coords
│   ├── Aoc/Day.hs                    -- type Day, type Answer
│   ├── Aoc/Days.hs                   -- registry: Map Int Day  (generated by scaffold, checked by test)
│   └── Aoc/Days/
│       ├── Day01.hs
│       └── DayNN.hs                  -- one module per day, added by the agent
├── test/
│   ├── Spec.hs                       -- hspec: sample-in → sample-answer, per day & part
│   ├── RegistrySpec.hs               -- fails if a DayNN.hs exists but isn't registered
│   └── days/
│       └── day07/
│           ├── sample.txt            -- committed (repo is private)
│           └── expected.txt          -- "1: 6\n2: 8"  (part: answer)
├── inputs/                           -- GITIGNORED. real inputs, fetched at run time
├── .pi/
│   ├── AGENTS.md                     -- the agent's brief: conventions, commands, definition of done
│   ├── settings.json                 -- provider/model/tools/project trust
│   └── extensions/langfuse-otel.ts   -- tracing
├── scripts/
│   ├── agent-run.sh                  -- THE entrypoint (ci + local)
│   ├── fetch-input.sh                -- AOC_SESSION → inputs/dayNN.txt (cached, 1 req/day)
│   ├── new-day.sh                    -- scaffolds module + registry line + test dir
│   └── jev-triage.mjs                -- post-run TypeSafe/Jev check (non-gating)
├── .github/
│   ├── ISSUE_TEMPLATE/day.yml        -- structured task intake
│   ├── workflows/ci.yml              -- build + test on every PR
│   ├── workflows/agent.yml           -- issue → PR
│   ├── workflows/agent.yml           -- label → solve or revise (one job, two modes)
│   └── workflows/git-ai.yml          -- installed by `git-ai ci github install`
└── PLAN.md
```

### 3.1 The day contract

Deliberately stringly-typed so 25 modules never fight the type system:

```haskell
-- src/Aoc/Day.hs
module Aoc.Day (Day (..), Answer) where

import Data.Text (Text)

type Answer = String          -- `show`n Integer, or a literal string for the rare non-numeric answer

data Day = Day
  { dayNumber :: Int
  , dayPart1  :: Text -> Answer
  , dayPart2  :: Text -> Answer   -- may be `const "TODO"` until part 2 is published
  }
```

```haskell
-- src/Aoc/Days/Day07.hs
module Aoc.Days.Day07 (day) where

import Aoc.Day
import Aoc.Input
import Data.Text (Text)
import qualified Data.Text as T

day :: Day
day = Day { dayNumber = 7, dayPart1 = part1, dayPart2 = part2 }

parse :: Text -> [Int]
parse = map readInt . T.lines

part1, part2 :: Text -> Answer
part1 = show . length . parse
part2 = show . sum . parse
```

`app/Main.hs` is ~30 lines: resolve day from the registry, read file or stdin, print the answer, exit
non-zero on unknown day/part. Tests import `Aoc.Days` and compare `Answer` strings.

### 3.2 Why this shape

- **One issue touches one module + one test dir** → merges never conflict, except the one-line registry
  entry. `scripts/new-day.sh` writes that line, and `RegistrySpec` fails loudly if it was forgotten.
- **Sample-driven tests are the agent's inner loop.** The issue gives sample input + sample answer, so
  `cabal test` is a real objective signal — not "does it look right".
- **No GHC extensions beyond `OverloadedStrings`.** The agent will write most of this code; boring code is
  reviewable code.
- **`Integer` everywhere** (AoC answers routinely exceed 32-bit). Use `readInt`/`readInteger` from
  `Aoc.Input`, never `read @Int`.

### 3.3 The one real input problem

Real inputs are personal and must not be committed. So:

- `inputs/` is gitignored; `scripts/fetch-input.sh` fills it from `AOC_SESSION` (cookie), caches per day,
  and refuses to fetch the same day twice.
- Unit tests only ever use `test/days/*/sample.txt`, so **CI without `AOC_SESSION` still passes** — the
  agent just can't report real answers. The runner treats a missing session as "sample-only mode": the PR
  body then says `real answers: not computed`.
- The PR body carries the answers for you to paste into AoC. They are never auto-submitted (D2).

---

## 4. Task intake: the issue contract

### 4.1 Template (`.github/ISSUE_TEMPLATE/day.yml`, an issue *form*)

Machine-readable header line first, then human paste:

```markdown
<!-- aoc: {"day": 7, "part": 2} -->
```

Fields:

| Field | Purpose |
|---|---|
| `day` (input 1–25), `part` (dropdown: 1 / 2 / both) | the machine-readable header above is rendered from these |
| `notes` | constraints for the agent |

There is no field for the statement, not even an optional one: an escape hatch that invites puzzle
text would defeat the point of fetching it. If the fetch fails, the fix is a fresh cookie.

The statement and the sample are **not** fields any more: the statement is fetched at run time into
`$WORK`, and the agent derives `test/days/dayNN/{sample.txt,expected.txt}` from it. Both are
gitignored, which is what makes a public repository possible. Old issues that paste a statement and a
sample still parse, so nothing already filed needs editing.

Auto-label on create: `aoc:new`.

### 4.2 Labels = the state machine

| Label | Set by | Meaning |
|---|---|---|
| `aoc:new` | template | filed, not dispatched |
| `aoc:ready` | **you** | hand off — this label is the only trigger |
| `aoc:claimed` | runner, immediately | lock; assignee = bot account |
| `aoc:in-progress` | runner | pi is running |
| `aoc:pr-open` | runner | PR awaiting your review |
| `aoc:changes-requested` | **you** | triggers a revise run on the existing branch |
| `aoc:done` | merge automation | merged |
| `aoc:failed` | runner | agent gave up or verify failed; comment explains |
| `aoc:hard` | you | escalate model for this issue (`aoc:ready` + `aoc:hard`) |

Rules enforced in the workflow, not in prose:

- Only `aoc:ready` dispatches. `issues: labeled` fires for every label, so the job's first step is
  `if: github.event.label.name == 'aoc:ready'`.
- `concurrency: { group: aoc-issue-${{ github.event.issue.number }}, cancel-in-progress: false }` — one run
  per issue, ever.
- First step re-reads the issue and refuses to run if `aoc:claimed` or `aoc:pr-open` is already present
  (belt and braces against double-click).
- If the body lacks the `<!-- aoc: -->` header, the runner comments the parse error, sets `aoc:failed`, and
  exits 0 (a red X on a label-triggered workflow is noise).

---

## 5. The runner (`scripts/agent-run.sh`)

One script, two modes. `TASK_MODE=local|ci` only changes where logs go and whether it pushes.

```text
STAGE 0  parse        gh issue view N --json body,labels -> $WORK/brief.md + aoc.json
STAGE 1  guard        refuse if claimed/pr-open; add aoc:claimed + aoc:in-progress
STAGE 2  branch       git switch -c aoc/day07-issueN origin/main   (local: reuse if exists)
STAGE 3  scaffold     scripts/new-day.sh 7, then apply the fixtures from the issue
STAGE 4  inputs       fetch-puzzle.sh 7 (statement, hard fail) + fetch-input.sh (real input)
STAGE 5  feedback     revise runs only: reviewer feedback newer than the last commit
STAGE 6  agent        pi ... (below), stdout -> $WORK/pi-events.jsonl
STAGE 7  verify       cabal build all && cabal test all ; file surface ; non-empty diff
STAGE 8  answers      cabal run aoc2026 -- 7 1 inputs/day07.txt   (both parts, sample+real)
STAGE 9  commit       git-ai-aware commit
STAGE 10 pr           push, gh pr create, issue -> aoc:pr-open
STAGE 11 report       comment: answers, commands, cost, trace URL, Jev triage
```

### 5.1 The pi invocation (the core of the whole thing)

```bash
pi --print \
   --provider openrouter \
   --model "${PI_MODEL:-openrouter/deepseek/deepseek-v4.1-flash}" \
   --thinking "${PI_THINKING:-high}" \
   --agent-dir "$WORK/pi-agent" \
   --approve \
   -e .pi/extensions/langfuse-otel.ts \
   --tools read,bash,edit,write,grep,find,ls \
   --session-id "aoc-${ISSUE}" \
   --mode json \
   @$WORK/brief.md \
   "Solve the task in brief.md. Follow .pi/AGENTS.md. Do not commit, push, or touch AoC."
```

Notes on each flag, because these are the ones that bite:

- `--print` + `--mode json`: one-shot, and every event lands in `pi-events.jsonl`. That file is the audit
  trail (and the source of the cost number and the git-ai transcript).
- `--agent-dir $WORK/pi-agent`: **hermetic config**. No `~/.pi/agent` in CI, no surprise extensions, no
  sessions leaking between runs. Auth comes from `OPENROUTER_API_KEY` in env.
- `--approve`: print/JSON modes cannot show the project-trust prompt; without this, `.pi/settings.json` and
  the extension are silently skipped. (Alternative: `defaultProjectTrust: "always"` in the *user* config,
  which is worse because it is global.)
- `--tools ...` allowlist: no `webfetch`, no `codemode`, no MCP. The agent edits files and runs cabal.
  Network still exists through `bash`; the CI job container is the real boundary.
- `--session-id aoc-<issue>`: deterministic, so a revise run can resume the same conversation and you
  can find the run locally with `pi --session aoc-42`.
- Pi is told not to commit: **the script commits**, so authorship and messages are consistent.
- Wrap with `timeout 25m` inside a `timeout-minutes: 30` step.

### 5.2 Verify gate (before any PR exists)

```bash
cabal build all
cabal test all                 # sample fixtures must be green
cabal run aoc2026 -- 7 1 test/days/day07/sample.txt   # must equal expected.txt
git diff --quiet && { echo "no changes"; gh issue comment ...; exit 1; }
```

Also enforced by the script: the diff may only touch `src/Aoc/Days/DayNN.hs`, `src/Aoc/Days.hs`
(one line), `test/days/dayNN/**`, `test/Spec.hs` (one line). Anything else → revert that file and note it in
the PR body. This is the cheapest possible defence against a runaway agent.

### 5.3 PR body (the artifact you actually read)

```markdown
## Day 07 part 2 — agent proposal

Answers
- part 1: `1043`
- part 2: `not computed (no AOC_SESSION)`

What changed
- `src/Aoc/Days/Day07.hs` (+38)  ·  `test/days/day07/*` (new)

Verification
- `cabal test all` — pass (2 samples)
- `cabal run aoc2026 -- 7 1 test/days/day07/sample.txt` → `1043`  ✓ matches expected

Run
- model: `…`  ·  turns: 14  ·  cost: $0.021  ·  wall: 6m12s
- langfuse: https://cloud.langfuse.com/trace/<id>
- git-ai: `git-ai stats <sha>`
- jev triage: addresses-task 0.94 · scope-respected 0.99   (advisory only)

Reviewer checklist
- [ ] answers pasted into adventofcode.com by me
- [ ] solution explained in the module's haddock header
```

---

## 6. CI integration (the complex part)

### 6.1 `ci.yml` — plain build/test, no agent, no secrets

Triggers: `pull_request`, `push` to main.

```yaml
jobs:
  build:
    runs-on: ubuntu-latest
    strategy: { fail-fast: false }
    steps:
      - uses: actions/checkout@v4
      - uses: haskell-actions/setup@v2
        with: { ghc-version: '9.12', cabal-version: '3.14' }
      - uses: actions/cache@v4
        with:
          path: |
            ~/.cabal/store
            dist-newstyle
          key: ${{ runner.os }}-ghc912-${{ hashFiles('**/*.cabal', 'cabal.project') }}
          restore-keys: ${{ runner.os }}-ghc912-
      - run: cabal update
      - run: cabal build all --enable-tests
      - run: cabal test all
      - run: cabal run aoc2026 -- 7 1 test/days/day07/sample.txt   # smoke
```

Pin `ghc-version` to the same `9.14.1` you run locally (or downgrade local — pick one and write it in
`.pi/AGENTS.md` so the agent's `cabal` matches CI).

### 6.2 `agent.yml` — issue → PR

```yaml
on:
  issues:
    types: [labeled]

permissions:
  contents: write
  issues: write
  pull-requests: write

concurrency:
  group: aoc-issue-${{ github.event.issue.number }}
  cancel-in-progress: false

jobs:
  solve:
    if: github.event.label.name == 'aoc:ready'
    runs-on: ubuntu-latest
    timeout-minutes: 45
    container: ghcr.io/OWNER/pi-haskell:1   # node 24 + pi + ghcup/cabal + git-ai, see 6.5
    steps:
      - uses: actions/checkout@v4
        with: { token: ${{ secrets.AOC_BOT_TOKEN }}, fetch-depth: 0 }

      - name: Install helper CLIs
        run: |
          command -v gh  || apt-get update && apt-get install -y gh
          command -v git-ai || curl -fsSL https://usegitai.com/install.sh | sh
          git-ai install-hooks

      - name: Solve
        env:
          GH_TOKEN: ${{ secrets.AOC_BOT_TOKEN }}
          OPENROUTER_API_KEY: ${{ secrets.OPENROUTER_API_KEY }}
          AOC_SESSION: ${{ secrets.AOC_SESSION }}
          LANGFUSE_PUBLIC_KEY: ${{ secrets.LANGFUSE_PUBLIC_KEY }}
          LANGFUSE_SECRET_KEY: ${{ secrets.LANGFUSE_SECRET_KEY }}
          LANGFUSE_HOST: ${{ secrets.LANGFUSE_HOST }}
          TYPESAFE_API_KEY: ${{ secrets.TYPESAFE_API_KEY }}
          PI_TYPESAFE_ENABLED: '1'
          GIT_AUTHOR_NAME: aoc-agent
          GIT_AUTHOR_EMAIL: aoc-agent@users.noreply.github.com
        run: ./scripts/agent-run.sh "${{ github.event.issue.number }}" ci

      - uses: actions/upload-artifact@v4
        if: always()
        with:
          name: pi-run-${{ github.event.issue.number }}
          path: |
            /tmp/aoc/pi-events.jsonl
            /tmp/aoc/brief.md
          retention-days: 30
```

**The gotcha that will cost you an hour:** PRs opened with the workflow's own `GITHUB_TOKEN` do **not**
trigger further workflows — so `ci.yml` would never run on the agent's PR. Fix by using a fine-grained PAT
(`AOC_BOT_TOKEN`: contents, issues, pull-requests: write) for checkout, push and `gh pr create`. Add a
branch-protection rule requiring `build` to pass, and the agent's PRs become normal PRs.

### 6.3 The revise path (`agent.yml --revise`) — your review drives the next turn

Trigger: `issues: [labeled]` on `aoc:changes-requested`.

- Find the open PR for the issue (`gh pr list --search "#N"`).
- Check out the PR branch.
- Append your latest review comments (`gh api repos/:o/:r/pulls/N/reviews` + issue comments) to
  `$WORK/brief.md`.
- `pi --continue --session-id aoc-<issue>` — same session, same context, so the agent has its own previous
  reasoning and your notes. **Local only**: a CI runner has no previous session, so a revise run there is a
  fresh conversation that reads the diff and the collected feedback instead.
- `git commit --amend`-free: new commit `address review: …`, push to the same branch.

### 6.4 `git-ai.yml`

Do **not** hand-write it. In a local clone, once milestone 5 starts:

```bash
git-ai ci github install      # writes/updates .github/workflows/git-ai.yml
git-ai ci github run --no-cleanup   # verify locally before committing
```

That workflow is what merges AI-authorship notes on PR/merge events. The agent job additionally runs
`git-ai install-hooks` (Pi already has an `install-hooks` preset entry — it printed `✓ Pi: Hooks already up
to date` on this machine), so each `git commit` in the runner carries notes. Because notes live in
`refs/notes/*` and are not pushed by a plain `git push`, the runner must push them explicitly:

```bash
git push origin "HEAD:refs/heads/$BRANCH"
git push origin 'refs/notes/*' || true      # git-ai may own this in ci mode; see 4.5
```

Verification for this milestone: `git-ai log`, `git-ai stats <sha>`, `git-ai blame src/Aoc/Days/Day07.hs`
on a fresh clone of the PR branch.

### 6.5 The container image (build once, poke rarely)

`infra/Dockerfile`:

```dockerfile
FROM node:24-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends \
      bash ca-certificates curl git gh ripgrep jq build-essential libgmp-dev zlib1g-dev pkg-config \
    && rm -rf /var/lib/apt/lists/*
RUN npm install -g --ignore-scripts @earendil-works/pi-coding-agent@<pinned>
RUN curl -fsSL https://usegitai.com/install.sh | sh
# ghcup + GHC 9.14.1 + cabal 3.16 (match local)
RUN curl -sSf https://get-ghcup.haskell.org | BOOTSTRAP_HASKELL_NONINTERACTIVE=1 \
      BOOTSTRAP_HASKELL_GHC_VERSION=9.14.1 BOOTSTRAP_HASKELL_CABAL_VERSION=3.16.1.0 sh
ENV PATH=/root/.ghcup/bin:$PATH
```

Cache `~/.cabal/store` between runs keyed on `hashFiles('**/*.cabal')` — a Haskell CI job without a store
cache is 4–8 minutes of pure waste per issue. Publish to GHCR from a manual workflow; pin the tag in
`agent.yml`. Fallback if the image is a hassle: drop `container:` and `uses: haskell-actions/setup@v2` in
the agent job too — it works, it just loses the network/credential boundary.

### 6.6 Secrets and permissions

| Secret | Used by | Notes |
|---|---|---|
| `OPENROUTER_API_KEY` | agent | the only paid dependency |
| `AOC_BOT_TOKEN` | agent | fine-grained PAT; needed so bot PRs trigger `ci.yml` |
| `AOC_SESSION` | agent | cookie value only, never the whole header line |
| `LANGFUSE_PUBLIC_KEY` / `LANGFUSE_SECRET_KEY` / `LANGFUSE_HOST` | agent | tracing; absent ⇒ extension no-ops |
| `TYPESAFE_API_KEY` | agent | Jev triage, optional |

Use an **Environment** (`aoc-agent`) with required reviewers if you want a human click before spend. For a
solo repo, secrets + branch protection is enough.

### 6.7 Cost guardrails (concrete, not aspirational)

- `timeout-minutes: 45` on the job, `timeout 25m` around `pi`.
- One run per issue (`concurrency`), and the runner exits immediately when a PR already exists.
- Free-tier job minutes: runner minutes are free for public repos; for a **private** repo you're on the
  2,000 min/month free tier, so the container + store cache matters (a cold Haskell build per issue eats
  ~10 min). Local mode is free — use it for hard days.
- Log `usage.cost` from `pi-events.jsonl` into the PR comment so spend is visible per issue.
- `aoc:hard` is the only road to a pricier model, and it is a human label.

---

## 7. The bespoke Pi config (`.pi/`)

Nothing from this session's config. Three committed files.

### 7.1 `.pi/settings.json`

```json
{
  "$schema": "https://pi.dev/schemas/settings.schema.json",
  "defaultProvider": "openrouter",
  "defaultModel": "deepseek/deepseek-v4.1-flash",
  "defaultThinkingLevel": "high",
  "defaultTools": ["read", "bash", "edit", "write", "grep", "find", "ls"],
  "defaultProjectTrust": "ask"
}
```

`defaultProjectTrust: "ask"` is the honest value; CI passes `--approve` explicitly.

### 7.2 `.pi/AGENTS.md` (the real spec — this is what makes the agent reliable)

Keep it short and imperative. Contents that matter:

1. **Definition of done**: `cabal build all` and `cabal test all` green, module registered, haddock header
   explains the algorithm in 3–6 lines, only day-scoped files touched.
2. **Commands** (exact, copy-pasteable): build, test, run sample, run real input.
3. **Style**: `Integer`, `Data.Text` not `String`, `Data.Map`/`Seq`/`Vector` before writing a custom
   structure, `OverloadedStrings` only, no `lens`, no partial functions (`head`, `fromJust` → `case`).
4. **Forbidden**: committing, pushing, `git reset --hard`, editing other days, editing `cabal` deps without
   a note in the PR, network calls to adventofcode.com.
5. **Input handling**: sample file path, real input path, both optional; never read `inputs/` from a test.
6. **When stuck**: stop after two failed attempts on the same test, write `.agent-notes.md` with what was
   tried, exit. The runner turns that into an `aoc:failed` comment.

### 7.3 Model choice

| Label | Model | Reason |
|---|---|---|
| default | `openrouter/deepseek/deepseek-v4.1-flash` | cheap, adequate for AoC-sized problems, plenty of Haskell pattern mass |
| `aoc:hard` | one tier up (e.g. a Claude/GPT-class model via OpenRouter) | a specific puzzle defeated the default twice |

No `worker`/`scout`/`oracle` scaffold — a single `pi --print` run is the whole agent. Sub-agents would need
the `pi-subagents` extension, and the value for a one-file change is negative.

---

## 8. Langfuse tracing

**Design change (made during implementation):** the original plan for this section was a bespoke
~150-line OTLP extension. That was unnecessary — Langfuse publishes an official plugin for Pi
(`@langfuse/pi-observability-plugin`) which records prompts, turns, model generations with tokens and
cost, and tool calls. It is pinned, installed, and configured instead of reimplemented. Less code,
maintained by the people who own the schema.

### How it is wired

- `scripts/agent-run.sh` installs `npm:@langfuse/pi-observability-plugin@0.1.2` into the *effective
  agent directory*: the hermetic `$WORK/pi-agent` in CI, the operator's own `~/.pi/agent` locally.
- Credentials come from the environment, which takes precedence over the plugin's config file:
  `LANGFUSE_PUBLIC_KEY`, `LANGFUSE_SECRET_KEY`, `LANGFUSE_BASE_URL`.
- `LANGFUSE_TRACING_ENVIRONMENT` defaults to `aoc-agent`, so agent runs are separable from
  interactive sessions in the Langfuse UI. `AOC_TRACE=0` disables tracing for one run.
- **Tracing failure must never fail a run.** The install is non-fatal (a failed install logs one line
  and the run continues untraced), and an exception record Action annotates the exception.
- `scripts/langfuse-link.sh` prints a UI link to the trace after the run: it asks the API for the
  newest observation in `aoc-agent` since the run started, resolves the project id, and builds
  `${LANGFUSE_BASE_URL}/project/<id>/traces/<traceId>`. Best-effort: no keys, no match, or an API
  error all mean "no link", exit 0.
- The link goes into the PR body. When it is missing the body says so rather than claiming a trace.

### What this cannot do

The plugin derives the Langfuse session id from Pi's own session uuid, not from our
`--session-id aoc-<issue>`, so an issue number is **not** a searchable session key. Identification is
by environment plus time window plus model, which is exactly what `langfuse-link.sh` does. Do not
promise a reader that `aoc-42` identifies a trace.

### Verified

- Plugin installs into a fresh `--agent-dir` and loads (`pi --agent-dir … install` → `pi list`).
- A run with the hermetic agent dir and env credentials produced observations tagged
  `environment=aoc-agent`, and the run itself exited 0 with the expected output.
- `scripts/langfuse-link.sh --since <20 minutes ago> --environment aoc-agent` returned a real
  `cloud.langfuse.com/project/<id>/traces/<traceId>` URL.

### Still to do

- Preinstall the plugin in the CI container image (M7.1) so a cold run does not spend seconds on npm.
- Decide whether `environment` should distinguish `ci` from `local` (`ci` is already set there by the
  workflow, which is enough).

## 9. git-ai

Attribution records which lines an agent wrote, in git notes, without changing the diff. Pi is a
supported checkpoint preset, so this is configuration rather than code.

### Phase A — local (verified)

`git-ai status`, `git-ai log` and `git-ai stats` work here already: the agent's commit on the day
branch reports **0% human / 31% untracked / 69% AI**. The untracked third is the harness's own edits
(the generated registry and the cabal module list, which `scripts/new-day.sh` writes) — correctly
not credited to the model.

### Phase B — CI (wired, not yet proven)

- The agent job installs git-ai with the same installer the generated workflow uses, so the two
  cannot drift (`curl -fsSL https://usegitai.com/install.sh | bash`), and runs `install-hooks`
  best-effort. A missing hook must never fail a solve.
- `scripts/agent-run.sh` pushes `refs/notes/*` alongside the branch when `git-ai` is on `PATH`,
  because a plain `git push` does not send notes.
- `.github/workflows/git-ai.yaml` is `git-ai ci github install`'s own artifact (wrapped to 80
  columns), which reconciles authorship on pull request synchronize/merge events.

### Honest status

CI attribution is verified up to *installation and wiring*, not end to end: proving it needs a bot
pull request, which needs `AOC_BOT_TOKEN`. The definitive check, once that secret exists:

```bash
git clone git@github.com:shwoop/agent-of-code-2026-monad.git /tmp/aoc-verify
cd /tmp/aoc-verify
git fetch origin 'refs/notes/*:refs/notes/*'
git-ai log            # the agent commit shows an AI share
git-ai blame src/Aoc/Days/Day07.hs
```

Two unknowns to settle then, both experiments away: whether `git-ai ci github run` wants the merge
commit context it accepts flags for, and whether notes are better pushed by the runner (current
choice) or by that workflow.

## 10. Jev / TypeSafe

Advisory only — never a merge gate, never an authorization signal. A green test run and a low Jev score
disagreeing is the interesting case, not a tie to break.

**API (confirmed against `docs.typesafe.ai` and `GET /v1/models`):**

```
POST https://api.typesafe.ai/v1/systemone
Authorization: Bearer $TYPESAFE_API_KEY
{ "model": "jev-latest", "state": {...}, "questions": { "<id>": { "type": "noul", ... } } }
-> { "model": ..., "answers": { "<id>": { "type": "noul", "noul": 0.98 } }, "usage": {...} }
```

`scripts/jev-triage.mjs` sends the brief and the diff as the state and two `noul` questions, each with
`criteria.true`/`criteria.false` so the model gets a definition of both ends rather than one sentence:
*does this diff address the requested day and part*, and *does it stay inside the day's own files*.

**Observed behaviour (two live probe diffs, ~1k state tokens each):**

| Diff | addresses_task | respects_scope |
|---|---|---|
| Nonsense edit to a seeded module | 0.02 | 0.38 |
| The real Day 7 solution, against its *fake* issue statement | 0.25 | 0.95 |

The second row is the point of the exercise: the fake issue's statement describes a puzzle that the
passing, sample-driven tests do not encode, and Jev noticed. `cabal test` was green; the statement was
not implemented. That is exactly the review signal this is for.

**Second use, not yet wired:** failure bucketing on `aoc:failed` — classify `.agent-notes.md` as
`{wrong-approach, parse-error, too-slow, gave-up}` so a dashboard over 25 issues means something.

Keep the state small: brief and diff, no transcript, no secrets. Silent on every failure path — no key,
network error, or non-2xx prints nothing and exits 0, because a reviewable pull request must not fail
because triage did.

## 11. Build order (each milestone ends in a verification you can see)

M0 **Bootstrap** — `git init` private repo, cabal skeleton, `Aoc.Input`, `Aoc.Day`, one fake day
(`test/days/day01/sample.txt` with a made-up puzzle), `cabal test` green locally.
*Verify:* `cabal build all && cabal test all` on a clean clone.

M1 **Intake** — issue form, labels created by a small `scripts/setup-labels.sh`, `agent-run.sh` stageless
(stages 0,1 only: parse + label transitions).
*Verify:* file an issue, add `aoc:ready`, watch it become `aoc:claimed` → `aoc:in-progress` and stop.

M2 **Local agent loop** — stages 2–9 for `TASK_MODE=local`. Run on the fake day.
*Verify:* a real PR appears on GitHub from a `pi` run on your laptop, `cabal test` green, PR body has answers
and cost.

M3 **CI parity** — `ci.yml`, `agent.yml`, `AOC_BOT_TOKEN`, branch protection, store cache.
*Verify:* a second fake day solved entirely on Actions; `ci.yml` runs on the bot PR (proves the PAT).

M4 **Langfuse** — extension + `AOC_DAY/AOC_PART` env + trace URL into the PR body.
*Verify:* trace in Langfuse shows turns, tool spans, token counts, cost matching the JSONL.

M5 **git-ai** — Phase B above.
*Verify:* fresh clone + `git-ai log` on the PR merge commit.

M6 **Jev** — triage script, non-gating.
*Verify:* the comment appears and a score lands on the trace.

M7 **Hardening** — container image, allowed-file-set enforcement, the revise path, `.agent-notes.md` handling,
failure labels, a `docs/runbook.md` (what to do when a run hangs, when the input fetch 429s, when the agent
rewrites the cabal file).

M8 **Day 1, for real.** First live issue. Expect to spend the day on the harness, not the puzzle.

---

## 12. Risks

| Risk | Mitigation |
|---|---|
| AoC's stance is "don't use AI for AoC" and "don't publish puzzle text or inputs" | Repo private, inputs gitignored, no publishing; this is a personal harness, answers reviewed and submitted by a human. Your call — just don't publish the repo. |
| Agent rewrites things it shouldn't | Allowed-file-set check in the runner + `cabal test` + small diffs + you review every PR |
| Prompt injection via puzzle text (AoC text is not attacker-controlled, but the pattern is) | tool allowlist, no web tool, CI container, no secrets reachable except the ones the run needs |
| Cold Haskell build eats CI minutes | `~/.cabal/store` cache + prebuilt container image |
| Two days solved in parallel conflict on `src/Aoc/Days.hs` | one-line registry edit + rebase; `RegistrySpec` catches a dropped entry |
| Runaway spend | per-issue concurrency, 25-minute timeout, cost in the PR comment, local mode for hard days |
| Bot PR doesn't trigger `ci.yml` | fine-grained PAT (`AOC_BOT_TOKEN`) instead of `GITHUB_TOKEN` for push/PR |
| Langfuse OTLP shape drifts | extension is no-op without keys; fallback to legacy ingestion API |
| `AOC_SESSION` expires mid-December | sample-only mode already works; failed fetch degrades to "no real answers" rather than a red run |

## 13. Decisions and what is still open

Settled during implementation:

| Question | Answer |
|---|---|
| Repo private? | Yes, private. Puzzle text and personal inputs never reach a public surface. |
| Local-first or CI-first? | Local first (M2), CI second (M3). That order paid for itself: every harness bug was found on a fake day, locally, for under a cent. |
| Auto-submit answers? | No. Answers are printed into the PR body for a human to paste. |
| Bespoke Langfuse extension? | No — the official plugin, pinned. See §8. |

Still open, each blocking one verification:

1. **`OPENROUTER_API_KEY`** as a repository secret. Without it a CI solve fails at stage 6
   (`the model returned an error`) — that is the failure path working correctly, but it is the one
   thing standing between "built" and "solves on Actions".
2. **`AOC_BOT_TOKEN`** (fine-grained PAT). Needed so the bot's own PRs get a `build` check, and so
   branch protection is meaningful. `docs/GITHUB_SETUP.md` §2 has the scopes.
3. **`AOC_SESSION`**, for real inputs and therefore real answers. Until then every run is sample-only,
   which is a legitimate mode but not a solve.
4. ~~The TypeSafe request shape~~ — confirmed against the published OpenAPI spec and verified with two
   live requests; `scripts/jev-triage.mjs` now speaks `POST /v1/systemone` correctly.
5. **`PI_MODEL_HARD`** — the `aoc:hard` escalation target is still a placeholder id. Pick one when a
   real puzzle defeats the default twice.
6. **A first container build** (`image.yml` dispatch), if you want the pinned image rather than
   `haskell-actions/setup` in the agent job.
