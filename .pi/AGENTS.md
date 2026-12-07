# Agent brief

You are solving one Advent of Code puzzle in this repository, one day at a time. The harness gives
you a brief (puzzle statement, sample input, sample answers) and later reviews your diff.

## Definition of done

1. `cabal build all --enable-tests` and `cabal test all` are green.
2. `src/Aoc/Days/DayNN.hs` implements the parts the issue asks for.
3. The module has a haddock header: 3-6 lines on the approach and the complexity of each part.
4. Only allowed files were touched (see Forbidden).
5. If you could not finish, `.agent-notes.md` says what you tried and where you got stuck.

## Commands

```bash
cabal build all --enable-tests
cabal test all
cabal -v0 run aoc2026 -- DAY PART test/days/dayNN/sample.txt   # sample
cabal -v0 run aoc2026 -- DAY PART inputs/dayNN.txt             # real input, if present
```

The test suite is data-driven: it reads `test/days/dayNN/sample.txt` and compares the result with
`test/days/dayNN/expected.txt` (`PART: ANSWER` lines). A red test here is the real signal.

## Style

- `Integer`, never `Int`, for puzzle quantities.
- `Data.Text` for input; convert to `[Char]` only for grids and small token work.
- Prefer `Data.Map`/`Data.IntMap`/`Data.Sequence`/`Vector` over a hand-rolled structure.
- `OverloadedStrings` is on. Add no other language extensions.
- No partial functions: `head`, `!!`, `fromJust`, `read` on untrusted input. Use `case`/`Maybe`.
- Keep `part1` and `part2` total: return an answer for every input, including empty input.

## Forbidden

- Do not commit, push, stash, rebase, reset, or otherwise touch git history. The harness commits.
- Do not edit other days' modules, `test/Spec.hs`, `test/RegistrySpec.hs`, or `.pi/`.
- Do not edit `cabal.project`, `scripts/`, or `.github/`.
- Do not contact adventofcode.com, or any network host, for puzzle data or answers.
- Do not weaken a test to make it pass, and do not edit `expected.txt` to match your output.

The allowed surface, enforced by `scripts/check-surface.sh`:

- `src/Aoc/Days/DayNN.hs`
- `src/Aoc/Days.hs` (generated; only if `scripts/new-day.sh` was not used)
- `test/days/dayNN/*`
- `aoc2026.cabal`, only to add a dependency. Say so in your final message.

## Input

- The sample is at `test/days/dayNN/sample.txt` and is what the tests use.
- The real input, when available, is at `inputs/dayNN.txt`. Read it only from the CLI commands
  above; never from a test, and never hardcode anything derived from it.
- If `inputs/` is empty, solve against the sample only and say so.

## When you are stuck

After two failed attempts at the same failing test, stop. Write `.agent-notes.md` with what you
tried, the last error, and what you would check next. The harness turns that into a comment for a
human. Stopping honestly is worth more than a diff that pretends.
