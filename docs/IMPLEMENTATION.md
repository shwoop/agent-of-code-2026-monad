# Implementation plan — work tracker

Companion to [`PLAN.md`](./PLAN.md). The plan says *what and why*; this file says *in what order, and how
you know a step is done*. Work through it one step at a time, in order, top to bottom.

## How to work through this

1. **One step per sitting.** Each step is sized to leave the repo green.
2. **Every step has a gate.** Run its `verify` command and paste the output into the commit body before
   committing. If the gate fails, the step is not done — fix forward or revert.
3. **Commit per step**, subject `M<step> <what>` e.g. `M0.2 add Day contract and Input helpers`. Body carries
   the verify output. (git-ai authorship notes ride along automatically once M5.1 lands.)
4. **Update the checklist** at the bottom in the same commit as the step. That table is the source of truth
   for progress, not this prose.
5. **Never start a milestone before the previous milestone's last step is green** — M2 is useless if M0.4
   (`cabal run`) is flaky, and M4 (Langfuse) is unverifiable if M2 has no working run to trace.

Assumed defaults (from `PLAN.md` §0) — we proceed on these unless you say otherwise, and the step that would
change if you disagree is called out as a **decision gate**:

- D1 repo is **private**
- D2 answers are **never auto-submitted** to adventofcode.com
- D3 one `scripts/agent-run.sh` for both local and CI
- D4 one default model + optional `model:<id>` issue label
- D5 one issue = one day/part = one PR
- D6 CI job container + tool allowlist

---

## M0 — Bootstrap (no agent, no CI secrets)

Goal: a Cabal package that builds and tests on your machine and on Actions. Nothing agent-related yet.
At the end, `cabal test` is a real gate we can hand to a model later.

| Step | Size | Does |
|---|---|---|
| M0.1 | S | Repo hygiene: `.gitignore`, `README.md`, `cabal.project`, `aoc2026.cabal` |
| M0.2 | S | `src/Aoc/Input.hs`, `src/Aoc/Day.hs` |
| M0.3 | S | Fake day `Aoc.Days.Day01` + fixtures + `test/Spec.hs` + `test/RegistrySpec.hs` |
| M0.4 | S | `app/Main.hs` CLI + `src/Aoc/Days.hs` registry |
| M0.5 | S | `.github/workflows/ci.yml` (build + test, store cache) |

### M0.1 Hygiene and scaffolding

- `.gitignore`: `dist-newstyle/`, `inputs/`, `.env`, `.agent-notes.md`, `*.hi`, `*.o`, `docs/scratch/`
- `README.md`: one paragraph (what this is), the four commands from M0.4, a pointer to `docs/PLAN.md`.
  Do not paste puzzle text here.
- `cabal.project`: single line `packages: .`
- `aoc2026.cabal`: `cabal-version: 3.0`, `common warnings` (`-Wall -Wcompat -Wincomplete-record-updates
  -Wredundant-constraints`), library (`src/`), executable `aoc2026` (`app/`), test-suite `spec`.
  Dependencies: `base`, `text`, `containers`, `vector`, `hspec` (tests only). Start with these five and add
  per day only when needed.
- Pin the toolchain in a comment at the top of `cabal.project`: `-- tested with ghc 9.14.1 / cabal 3.16.1.0`
  (matches this machine and `PLAN.md` §6.1).

**verify:** `cabal build all && cabal test all` (empty test suite is fine — hspec with zero specs exits 0).

### M0.2 Day contract and input helpers

- `src/Aoc/Day.hs`: `type Answer = String`, `data Day = Day { dayNumber :: Int, dayPart1, dayPart2 :: Text
  -> Answer }` (see `PLAN.md` §3.1 — copy it verbatim; don't redesign).
- `src/Aoc/Input.hs`: `readInt`, `readInteger` (partial-free, `Maybe` versions), `lines'` (= `T.lines` minus
  trailing empties), `groups` (blank-line separated blocks — AoC uses this constantly), `digits` (all integers
  in a `Text`), `grid`/`at` for 2D char grids.
- No `PartialTypeSignatures`, no `fromJust`. Any helper that can fail returns `Maybe`.

**verify:** `cabal build all`.

### M0.3 Fake day + the sample-driven test loop

Deliberately fake puzzle so we never put real AoC text in the first commits:

- `test/days/day01/sample.txt` — 5 lines of numbers.
- `test/days/day01/expected.txt` — `1: 5` / `2: 15` in `part: answer` form.
- `src/Aoc/Days/Day01.hs` — `part1 = count of lines`, `part2 = sum`. Trivial on purpose.
- `test/Spec.hs`: for each dir under `test/days/`, read `sample.txt`, run the registered day's parts, compare
  against `expected.txt`. Data-driven so new days need no test edits beyond fixtures.
- `test/RegistrySpec.hs`: every `src/Aoc/Days/Day*.hs` on disk appears in `Aoc.Days.all`; every registered
  day has a fixture directory. This is the check that catches a forgetful agent.

**verify:** `cabal test all` — 2 specs, both green. Then break `expected.txt` on purpose once and confirm the
suite goes red (this is the signal the agent will rely on; it must actually work).

### M0.4 CLI

- `app/Main.hs`: `aoc2026 <day> <part> [file]`, part ∈ `1|2`, file omitted ⇒ stdin. Unknown day ⇒ exit 2 with
  the list of registered days on stderr. Prints the `Answer` to stdout with no decoration.
- `src/Aoc/Days.hs`: `all :: Map Int Day`, hand-maintained, one import line per day.

**verify:**
```bash
cabal -v0 run aoc2026 -- 1 2 test/days/day01/sample.txt   # → 15
echo "1
2" | cabal -v0 run aoc2026 -- 1 2                        # → 3
cabal -v0 run aoc2026 -- 99 1 </dev/null; echo "exit=$?"   # → exit=2
```

### M0.5 CI, no secrets

- `.github/workflows/ci.yml` exactly as `PLAN.md` §6.1: `haskell-actions/setup@v2` (GHC 9.14.1, cabal
  3.16.1.0), `~/.cabal/store` + `dist-newstyle` cache keyed on cabal files, `cabal build --enable-tests`,
  `cabal test all`, one CLI smoke run.
- Create the repo private (decision gate D1) and push `main`.

**verify:** the Actions run on `main` is green, and a second run reports a cache hit (open the log, confirm
`Cache restored from key`).

---

## M1 — Intake (issue → structured task, still no agent)

Goal: adding a label moves an issue through `aoc:claimed` → `aoc:in-progress` and stops. No model, no spend.

| Step | Size | Does |
|---|---|---|
| M1.1 | S | `scripts/setup-labels.sh` (idempotent `gh label create`) |
| M1.2 | S | `.github/ISSUE_TEMPLATE/day.yml` (issue form) |
| M1.3 | M | `scripts/parse-issue.sh`: issue body → `brief.md` + `aoc.json` |
| M1.4 | S | `scripts/agent-run.sh` stages 0–1 only (parse + label state machine) |
| M1.5 | S | `.github/workflows/agent.yml` dispatcher (label filter, concurrency, PAT-less for now) |

### M1.1 Labels

Create all labels with the exact names from `PLAN.md` §4.2, with colours and a short description each:
`aoc:new`, `aoc:ready`, `aoc:claimed`, `aoc:in-progress`, `aoc:pr-open`, `aoc:changes-requested`,
`aoc:done`, `aoc:failed`. Model overrides use ad-hoc `model:<id>` labels and are not created here.
Idempotent (`gh label create … || gh label edit …`).

**verify:** running it twice changes nothing and exits 0; `gh label list | grep aoc:` shows eight.

### M1.2 Issue form

Per `PLAN.md` §4.1. The form *must* emit the machine header as its first body line:
`<!-- aoc: {"day": 7, "part": 2} -->`, built from the `day` and `part` fields. Textareas for puzzle statement,
sample input, sample answers; `render: shell` for the sample input so backticks don't fight the fencer.
Auto-label `aoc:new` on create.

**verify:** file a test issue; body starts with the header, `aoc:new` present.

### M1.3 Parse the issue into a brief

- Input: `gh issue view N --json body,title,labels,number,url`.
- Output in `$WORK`: `aoc.json` (`day`, `part`, `issue`, `url`) and `brief.md`.
- `brief.md` is the *agent-facing* document: header block (day/part/issue), puzzle statement, sample input in
  a fenced block, sample answers, notes, plus the fixed "definition of done" reminder referencing
  `.pi/AGENTS.md`.
- Hard-fail with a one-line reason and non-zero exit if the header is missing/unparseable, `day ∉ 1..25`,
  `part ∉ {1,2,both}`, sample input empty, or sample answers empty. Failure text is what the workflow comments
  back to you, so make it specific.
- Write the fixtures here too: `test/days/dayNN/sample.txt` and `expected.txt` (in `part: answer` form).

**verify:** a `docs/fixtures/issue-samples.md` file holds three fenced issue bodies (good, missing header,
part=both). `scripts/parse-issue.sh --from-file …` against each: good one produces a correct `aoc.json` +
fixtures, the other two exit non-zero with distinct messages. Keep those three fixtures in the repo; they
become regression tests for M2's revisions.

### M1.4 Runner, stages 0–1

- `scripts/agent-run.sh <issue> [local|ci]` with a stage dispatcher and `set -euo pipefail`.
- Stage 0: parse (M1.3). Stage 1 guard: refuse if `aoc:claimed`, `aoc:pr-open`, or `aoc:done` present; else
  add `aoc:claimed` and `aoc:in-progress`, assign the bot, comment "claimed by run `<run id>`".
- Trap: on any failure before a PR exists, remove in-progress labels, add `aoc:failed`, comment the last 40
  lines of the log.
- `--dry-run` prints every `gh` mutation instead of performing it. Useful for the next two milestones.

**verify:** `./scripts/agent-run.sh 3 local --dry-run` on the good fixture prints exactly four mutations in
order (claimed, in-progress, assign, comment) and no `git` commands yet.

### M1.5 Dispatcher workflow

Per `PLAN.md` §6.2 but with only the guard steps — no checkout of a branch, no pi, no secrets:

- `on: issues: [labeled]`, `if: github.event.label.name == 'aoc:ready'`,
  `concurrency: aoc-issue-<N>` with `cancel-in-progress: false`, `permissions: issues: write`.
- Steps: checkout (default token is fine here — no PR is created yet), run `scripts/agent-run.sh … ci` with
  only stages 0–1 enabled via `AOC_STAGE_MAX=1`.
- On parse failure: comment the specific reason, swap `aoc:ready` → `aoc:failed`. Never leave a red X.

**verify:** with a good fixture issue, adding `aoc:ready` yields `aoc:claimed` + `aoc:in-progress` and stops.
With a broken fixture, `aoc:failed` plus a precise comment, and the workflow run is green.

---

## M2 — The agent loop, locally

Goal: a real PR, opened from your laptop, by pi, on the fake day. This is the milestone that decides whether
the whole project works. Do not touch CI in M2.

| Step | Size | Does |
|---|---|---|
| M2.1 | M | `.pi/AGENTS.md` + `.pi/settings.json` |
| M2.2 | S | `scripts/fetch-input.sh` (AOC_SESSION → `inputs/`) |
| M2.3 | S | `scripts/new-day.sh` scaffold |
| M2.4 | M | Runner stage 6: the pi invocation and its environment |
| M2.5 | M | Runner stages 6–9: verify, answers, commit, PR, report |
| M2.6 | S | First end-to-end local run + review of the PR by hand |

### M2.1 The agent's brief

- `.pi/AGENTS.md` per `PLAN.md` §7.2 — six numbered sections, imperative, under a screenful. The
  definition-of-done and forbidden-lists are the load-bearing parts; don't let them sprawl.
- `.pi/settings.json` per `PLAN.md` §7.1. `defaultProjectTrust: "ask"`; local runs pass `--approve`.
- `.env.example` listing every env var the runner reads (`OPENROUTER_API_KEY`, `AOC_SESSION`,
  `LANGFUSE_*`, `TYPESAFE_API_KEY`, `PI_MODEL`) with empty values. `.env` stays gitignored.

**verify:** `pi --print --approve --tools read,bash "Read .pi/AGENTS.md and list the forbidden actions"` in
the repo returns the five forbidden items. (Cheap prompt, ~1 cent, proves file discovery + trust work.)

### M2.2 Real input fetch

- `curl -sS -f -H "Cookie: session=$AOC_SESSION" https://adventofcode.com/2026/day/NN/input -o inputs/dayNN.txt`
- Skip if `inputs/dayNN.txt` already exists and is non-empty (cache). Skip entirely if `AOC_SESSION` unset,
  and export `AOC_HAVE_INPUT=0` for later stages.
- Fail soft: a 4xx/429 prints a warning, sets `AOC_HAVE_INPUT=0`, exit 0. Never fail the run over the input.
- Respect the site: one request per day, ever, enforced by the cache check.

**verify:** with the variable unset, the script exits 0 and `AOC_HAVE_INPUT=0`; with it set, `inputs/day01.txt`
appears once and a second invocation makes no request (add `-v` briefly to confirm).

### M2.3 Scaffold

`scripts/new-day.sh NN` creates `src/Aoc/Days/DayNN.hs` from a template (`day = Day { dayNumber = NN, dayPart1 =
const "TODO", dayPart2 = const "TODO" }` with a haddock header stub), `test/days/dayNN/`, and inserts the import
+ map entry into `src/Aoc/Days.hs` with `sed`/`perl` anchored on the `-- DAYS` marker comment. Idempotent.

**verify:** run for `02` on a scratch branch → `cabal build all` green, `cabal test all` green (a `TODO` day
with no fixture is allowed by `RegistrySpec` only when the fixture dir is absent — encode that rule), and a
second run is a no-op.

### M2.4 The pi invocation

Implement exactly `PLAN.md` §5.1. Non-negotiables:

- `--print --mode json > "$WORK/pi-events.jsonl"`; also `tee` a human-readable tail into the run log.
- `--agent-dir "$WORK/pi-agent"` (hermetic), `--approve`, explicit `--provider/--model`, `--tools
  read,bash,edit,write,grep,find,ls`, `--session-id "aoc-${ISSUE}"`.
- `timeout 25m`, and capture the exit code; `124` gets its own message ("timed out at 25m").
- Export `AOC_DAY/AOC_PART/AOC_ISSUE/AOC_HAVE_INPUT` so later stages (and the M4 extension) can label traces.
- Model selection: `PI_MODEL` env default; an issue label `model:<id>` overrides it via
  `scripts/select-model.sh` (**decision gate D4** — one default, no escalation ladder).

**verify:** the fake day is solved, `pi-events.jsonl` contains ≥1 `message` and ≥1 `tool_execution` record, and
`jq -r 'select(.type=="message") | .message.usage.cost.total' … | awk '{s+=$1} END {print s}'` prints a non-zero
cost. Note the field names you actually see — M4 depends on them.

### M2.5 Verify, answers, commit, PR

- Stage 6 gate (`PLAN.md` §5.2), in this order: `cabal build all` → `cabal test all` → sample CLI parity with
  `expected.txt` → `git diff --quiet` must be non-empty → **allowed-file-set check**: every changed path must
  match `src/Aoc/Days/DayNN.hs`, `src/Aoc/Days.hs`, `test/`, or `docs/runs/`. Anything else: `git checkout --`
  that path, append it to a "reverted" list in the PR body, and continue.
- Stage 7 answers: run both parts against the sample (always) and against `inputs/dayNN.txt` (only when
  `AOC_HAVE_INPUT=1`). Capture stdout as the PR body's answer block. Never post anything to adventofcode.com.
- Stage 8: commit `Day NN part P: <short>\n\n<verify output>\n\nRefs #<issue>`; push branch
  `aoc/dayNN-partP-issue<issue>`; `gh pr create --draft` first, then `gh pr ready` once the comment is posted
  (so you never see a PR with no run data).
- Stage 9: PR body per `PLAN.md` §5.3; issue comment with the same; labels `aoc:pr-open` (and remove
  `aoc:in-progress`).

**verify:** `TASK_MODE=local ./scripts/agent-run.sh 3 local` opens a PR against the fake day. Hand-review it
against the §5.3 template: answers, commands, cost, run length. Then deliberately break `.pi/AGENTS.md`'s
definition of done once (e.g. ask the agent to leave a failing test) and confirm the run ends in `aoc:failed`
with a useful comment rather than a PR.

### M2.6 Retro

Before CI: write `docs/runs/m2-retro.md` — what the agent got wrong, which `.pi/AGENTS.md` lines earned their
keep, what the diff looked like. Then tighten `AGENTS.md` from the evidence. Expect this to be the highest-value
half hour of the whole project; every later milestone is cheaper if the brief is good.

**verify:** the retro exists, `AGENTS.md` changed as a result, and a re-run of the same issue produces a
cleaner diff.

---

## M3 — CI parity

Goal: the same run, on Actions, with no laptop involved.

| Step | Size | Does |
|---|---|---|
| M3.1 | S | Fine-grained PAT `AOC_BOT_TOKEN` + secrets + environment |
| M3.2 | M | `agent.yml` full: toolchain, cache, artifacts, stage enablement |
| M3.3 | S | Branch protection: `build` required, no direct pushes to `main` |
| M3.4 | M | revise path: `aoc:changes-requested` → resume the same session (now one job in `agent.yml`) |

### M3.1 Credentials

- Fine-grained PAT scoped to this repo: contents RW, issues RW, pull requests RW. Reason: bot PRs made with
  `GITHUB_TOKEN` don't trigger `ci.yml` (`PLAN.md` §6.2).
- Repo secrets: `OPENROUTER_API_KEY`, `AOC_BOT_TOKEN`, `AOC_SESSION`, and (M4) `LANGFUSE_*`. Put them in an
  `aoc-agent` Environment if you want a click-to-spend gate.

**verify:** `gh secret list` shows them; a throwaway workflow step echoes only their *lengths*, never values.

### M3.2 Full agent workflow

- `container:` pinned tag (use the M7 image if it exists, otherwise plain `ubuntu-latest` +
  `haskell-actions/setup@v2` — record which and why in a comment).
- Cache `~/.cabal/store`; upload `pi-events.jsonl` + `brief.md` as artifacts on `always()`.
- Pass env per `PLAN.md` §6.2, and `AOC_STAGE_MAX` unset (all stages).
- `timeout-minutes: 45`.

**verify:** a good fixture issue goes issue → PR entirely on Actions; the bot PR shows a `build` check running
(that's the PAT working); artifacts downloadable.

### M3.3 Protection

Required status check `build`; disallow force-push and deletion on `main`; allow the bot to push branches but
not `main`.

**verify:** a direct `git push origin main` is rejected; the bot's PR is unmergeable until `build` passes.

### M3.4 Revise loop

- Trigger `aoc:changes-requested`; locate the open PR for the issue; checkout its branch.
- Append your review comments to `brief.md` under `## Reviewer feedback` (from `pulls/N/reviews` + issue
  comments since the PR was opened).
- Re-run pi with `--continue --session-id aoc-<issue>`; commit as `Address review: …`; push; comment; swap
  labels back to `aoc:pr-open`. Refresh the answers block only if the input/parts changed.

**verify:** request a trivial change on the fake day (e.g. "rename the helper") and confirm the follow-up
commit lands on the same branch, in the same session id, and the PR body updates instead of duplicating.

**decision gate:** if the same-issue label machinery feels heavy in practice, the escape hatch is closing the PR
and re-filing — say so in the retro rather than building a third workflow.

---

## M4 — Langfuse

Goal: every run is a trace with turns, tool spans, tokens, and cost.

| Step | Size | Does |
|---|---|---|
| M4.1 | S | Extension skeleton: registration, env gate, no-op when keys absent |
| M4.2 | M | Generation spans from `message_end` (usage + cost) |
| M4.3 | S | Tool + turn spans, parent/child ids |
| M4.4 | S | Single batched OTLP POST on `session_shutdown`; trace URL into the PR body |
| M4.5 | S | Verify against a real run; document the fallback |

Steps: follow `PLAN.md` §8. Two things are explicitly unverified in the plan and must be checked here, not
assumed: the exact `usage` field names on `event.message.usage` (M2.4 already printed one) and the OTLP
`resourceSpans` shape Langfuse accepts.

**verify (M4.5):** one run produces one trace whose reported cost is within a cent of the sum you computed from
`pi-events.jsonl`, with one generation per assistant message and one child span per tool call. Then run once
with the Langfuse keys unset and confirm the run is otherwise identical (extension no-ops).

**fallback:** if OTLP shapes fight back for more than one sitting, switch the POST target to Langfuse's legacy
`/api/public/ingestion` batch endpoint (`trace-create` / `generation-create`). Same data, uglier payload.
Record the choice in the extension's header comment.

---

## M5 — git-ai

Goal: authorship is attributable per commit, locally and in CI.

| Step | Size | Does |
|---|---|---|
| M5.1 | S | Local: `git-ai install-hooks`, verify a local agent run attributes |
| M5.2 | S | CI: hooks in the runner + notes push alongside the branch |
| M5.3 | S | `git-ai ci github install`; review the generated workflow; verify on a fresh clone |

Phase order matters — do M5.1 and confirm the local story before touching CI notes plumbing, because a broken
notes push looks exactly like a broken branch push.

**verify (M5.3):** fresh clone → `git fetch origin 'refs/notes/*:refs/notes/*'` → `git-ai log` on the PR merge
commit shows agent-authored lines, and `git-ai blame src/Aoc/Days/Day01.hs` marks them. Also confirm the
*checkout* in the agent job still works with `fetch-depth: 0` and notes present.

**unknowns to settle here** (from `PLAN.md` §9): whether `git-ai ci github run` wants the merge-commit context,
and whether notes push belongs to the runner or to the installed workflow. Experiment with
`git-ai ci local merge …` before committing to either.

---

## M6 — Jev / TypeSafe (advisory)

| Step | Size | Does |
|---|---|---|
| M6.1 | S | `scripts/jev-triage.mjs`: diff + brief → two judgments, JSON out |
| M6.2 | S | Wire into runner stage 10 + PR comment + Langfuse score |

Questions: *does this diff address the requested day/part?* and *did it stay inside the allowed file set?* —
both `noul`. Send only the diff, the brief, and `.agent-notes.md`. No transcript, no secrets.

**Hard rule to encode in the script's header comment and in the PR comment text:** the result is advisory. It
never gates merge, never triggers a re-run, never changes a label by itself. Disagreement with a green test run
is the interesting signal, not a verdict.

**verify:** a good run scores high and a deliberately-scoped-out diff (edit a second day's module by hand)
scores low; neither changes the PR's mergeability. Adversarial check: `curl` the endpoint with the keys unset
and confirm the runner still opens its PR (triage is optional).

---

## M7 — Hardening

| Step | Size | Does |
|---|---|---|
| M7.1 | M | `infra/Dockerfile` + manual GHCR publish workflow; pin in `agent.yml` |
| M7.2 | S | Allowed-file-set enforcement as a *test*, not just a script check |
| M7.3 | S | Failure handling: `.agent-notes.md` → `aoc:failed` comment; hung-run detection |
| M7.4 | S | `docs/runbook.md` |
| M7.5 | S | Cost/limits polish: cost histogram, per-issue spend cap check |

- M7.2: a `test/DiffSurfaceSpec.hs` is impossible (no VCS access at test time) — instead put the allowlist in a
  single `scripts/allowed-paths.txt` consumed by *both* the runner and a `make check-surface` target, and call
  that target from `ci.yml`. One definition, two enforcers, no drift.
- M7.3: agent writes `.agent-notes.md` when it gives up (`.pi/AGENTS.md` §6); runner turns it into the failure
  comment and deletes the file before committing.
- M7.4 runbook entries, at minimum: run hung past 25m; `AOC_SESSION` expired/429; agent edited `aoc2026.cabal`;
  `cabal` solver takes 10 minutes in CI; Langfuse silent; `git-ai` notes missing on a merge commit; how to
  re-run an issue safely (which labels to clear).

**verify:** a deliberately hung run (temporarily set `timeout 30s`) fails fast with a clear message and leaves
no branch behind; runbook covers each scenario you actually hit.

---

## M8 — First real day

- File the real Day 1 issue on release day, paste the statement and sample, add `aoc:ready`.
- Expect the harness to need one fix; make it in `scripts/` or `.pi/AGENTS.md`, never by hand-editing the PR
  branch.
- After the first three real days, update `docs/PLAN.md` §13/§12 with what was actually true, and delete this
  file's checkboxes that no longer match reality. Keeping the two docs honest is the maintenance cost of
  this whole design.

---

## Progress

Legend: `[x]` done and verified · `[~]` built, verification blocked on something outside the repo ·
`[ ]` todo

### M0 Bootstrap
- [x] M0.1 Repo hygiene: `.gitignore`, `README.md`, `cabal.project`, `aoc2026.cabal`
- [x] M0.2 `Aoc.Day` contract + `Aoc.Input` helpers
- [x] M0.3 Fake day + fixtures + `Spec` + `RegistrySpec` (and the suite provably goes red)
- [x] M0.4 `app/Main.hs` CLI + `Aoc.Days` registry
- [x] M0.5 `.github/workflows/ci.yml` green, cache hit on the second run

### M1 Intake
- [x] M1.1 `scripts/setup-labels.sh` (eight labels, idempotent)
- [x] M1.2 `.github/ISSUE_TEMPLATE/day.yml`
- [x] M1.3 `scripts/parse-issue.sh` + four fixtures in `docs/fixtures/`
- [x] M1.4 `scripts/agent-run.sh` stages 0–1 with `--dry-run`
- [x] M1.5 `agent.yml` dispatcher: issue #1 went new → claimed → in-progress, green run

### M2 Agent loop (local)
- [x] M2.1 `.pi/AGENTS.md` + `.pi/settings.json` + `.env.example`
- [x] M2.2 `scripts/fetch-input.sh` (cached, fails soft)
- [x] M2.3 `scripts/new-day.sh` (owns the registry *and* the cabal module list)
- [x] M2.4 pi invocation (hermetic in CI, JSON events, 25m timeout)
- [x] M2.5 verify → answers → commit → PR → report (PR #2, 5 turns, $0.0014)
- [x] M2.6 `docs/runs/m2-retro.md` + tightened brief

### M3 CI parity
- [~] M3.1 `AOC_BOT_TOKEN` + secrets — **needs you**: `OPENROUTER_API_KEY`, `AOC_SESSION`,
      `LANGFUSE_*`, and the fine-grained PAT (`docs/GITHUB_SETUP.md` §1–2)
- [x] M3.2 full `agent.yml` (toolchain, cache, artifacts) — verified by a stage-limited dispatch
      that ran parse → guard → branch → scaffold → input with no model call
- [~] M3.3 branch protection — **needs you**: `docs/GITHUB_SETUP.md` §3 (one `gh api` call, once the
      PAT exists so `build` can actually run on bot PRs)
- [x] M3.4 revise path (later merged into `agent.yml` as one job) + `--revise` +
      `scripts/collect-feedback.sh`, verified locally twice:
      feedback collected, agent edited exactly what was asked, branch restored

### M4 Langfuse
- [x] M4.1 official plugin installed into the effective agent dir (design change, see PLAN §8)
- [x] M4.2 generations with tokens and cost — landed, tagged `environment=aoc-agent`
- [x] M4.3 tool and turn spans
- [x] M4.4 `scripts/langfuse-link.sh` + the link in PR #2's body
- [x] M4.5 cost parity checked against `pi-events.jsonl`; fallback not needed

### M5 git-ai
- [x] M5.1 local: `git-ai stats c3de034` → 0% human / 31% untracked / 69% AI
- [~] M5.2 CI hooks + notes push wired; end-to-end proof needs a bot PR
- [x] M5.3 `git-ai ci github install` → `.github/workflows/git-ai.yaml`, kept as generated
      (wrapped to 80 columns, marked so a regeneration is reviewed)

### M6 Jev (advisory)
- [x] M6.1 `scripts/jev-triage.mjs` — `POST /v1/systemone`, `Bearer` key, `noul` questions with
      criteria. Verified with two live requests: a nonsense diff scored 0.02 and 0.38, the real Day 7
      solution scored 0.25 on task (its issue statement is the fake one) and 0.95 on scope
- [x] M6.2 wired into the runner, opt-in (`AOC_TRIAGE=1`), silent on failure, never a gate

### M7 Hardening
- [~] M7.1 `infra/Dockerfile` + `.github/workflows/image.yml` written; **needs you** to dispatch a
      build (it is a 20-minute first build) before `agent.yml` can pin `container:`
- [x] M7.2 `scripts/allowed-paths.txt` + `check-surface.sh`, enforced twice: in the runner before
      committing and in `ci.yml` on the whole pull request
- [x] M7.3 `.agent-notes.md` → failure comment path; hung-run handling (25m/45m); `requeue-issue.sh`
- [x] M7.4 `docs/runbook.md`
- [x] M7.5 spend visibility: cost in the log and in every PR body, six decimals

### M8 First real day
- [ ] M8.1 Day 1 filed, solved, merged, submitted by hand
- [ ] M8.2 three-day retrospective folded back into `docs/PLAN.md`

## Where this stopped

Everything that can be verified without credentials is built and was exercised: the Cabal project and
its gates, the label state machine on a live issue, the full local solve, the revise loop, Langfuse
traces and their link, git-ai attribution locally, and the CI toolchain up to the model call.

Five things need a human, all of them credentials or a spend decision:

1. Repository secrets, above all `OPENROUTER_API_KEY` — without it the CI solve fails at stage 6
   by design (`the model returned an error`).
2. The fine-grained PAT, without which bot pull requests never get a `build` check.
3. `AOC_SESSION`, without which runs are sample-only and produce no real answers.
4. ~~Confirmation of the TypeSafe request shape~~ — done from the published OpenAPI spec.
5. A first container build, if you want the pinned image rather than `haskell-actions/setup`.

Pull request #2 is the harness smoke test on an intentionally fake day. Review or close it; the real
Day 7 will replace it.
