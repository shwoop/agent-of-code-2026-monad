# M2 retro — the first real agent loop

Two local runs against issue #1 ("day 7, both parts", a deliberately fake puzzle whose only
specification is a five-line sample and the answers `5` / `15`). Both runs: `deepseek-v4.1-flash-1017`,
thinking `high`, tools `read,bash,edit,write,grep,find,ls`, no real input (`AOC_SESSION` unset).

| Run | Turns | Cost | Outcome |
|---|---|---|---|
| 1 | 12 | $0.0044 | Agent solved it; the harness rejected its own correct run (bug below) |
| 2 | 5 | $0.0014 | PR #2 opened: sample parity green, diff inside the allowed surface |

## What the harness got wrong (not the agent)

1. **`git status --porcelain` collapses new directories.** A brand-new `test/days/day07/` appears as
   one line with a trailing slash, which matched no allowlist pattern, so a correct run failed its
   own gate. Fixed with `--untracked-files=all`; `check-surface.sh` also strips a trailing slash now.
   This is exactly the class of bug the fake day exists to find — before a real puzzle is at stake.
2. **`@me` does not resolve for a GitHub App token.** The first live dispatcher run spent the claim
   and then died silently, because `ghw` sent both the error and its own diagnostics to `/dev/null`.
   `ghw` now reports failures on stderr, the `ERR` trap names `BASH_COMMAND`, and the assignee step
   only runs when `AOC_ASSIGNEE` names a real login.
3. **`pi` exits 0 when the provider rejects every request.** A 400 from one upstream produced
   `exit=0` and an empty answer. The runner now reads the event stream and fails on any assistant
   message with `stopReason: "error"`. Exit codes from an agent are not a success signal.
4. **`cabal run -q` does not exist** (it is `cabal -v0 run`), and **macOS has no `timeout`**. Both are
   now handled in the scripts rather than assumed.

## What the brief earned

Lines in `.pi/AGENTS.md` that visibly changed the output:

- *"Keep `part1` and `part2` total"* + *"no `head`/`fromJust`"* — the module's haddock says so
  explicitly, and it composes `show . length . lines'` and `show . sum . digits` instead of parsing
  in each part.
- *"Integer, never Int"* — called out in the haddock, not just used.
- *"The module has a haddock header: 3-6 lines on the approach and the complexity"* — produced six
  lines with both complexities. Without the rule the module would have been undocumented.
- *"Only allowed files were touched"* — the diff is exactly `Day07.hs`, the generated registry, the
  cabal module list, and two fixture files. Nothing else, on the first attempt.

The data-driven test suite did the actual steering: the agent's loop was edit → `cabal test all` →
edit. It never guessed an answer; it converged on the sample.

## What is still untested

- **Real input.** Every answer so far is a sample answer. The first real day will exercise
  `fetch-input.sh`, the real-input answer path, and the "agent can't verify correctness" problem.
- **Part 2 after part 1 is merged.** Reusing an existing module is a different, harder task.
- **The give-up path.** No run has needed `.agent-notes.md`, so the failure comment is verified only
  by construction, not by a real stuck agent.
- **A genuinely hard puzzle.** Five turns on a toy says nothing about a 40-minute puzzle.

## Decision for December

Keep the default model. $0.004 for a solved toy is cheap enough that changing models on a hunch would
cost more in review time than it saves.

Superseded by issue #16: `model:<id>` labels are now the only per-issue override. The old `aoc:hard`
label and `PI_MODEL_HARD` escalation target were removed.
