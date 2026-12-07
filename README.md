# agent-of-code-2026-monad

An agent solves [Advent of Code 2026](https://adventofcode.com/2026) in Haskell, one GitHub issue at a time.
File an issue with a puzzle, add a label, get a pull request to review.

The design lives in [`docs/PLAN.md`](docs/PLAN.md); the ordered work tracker is
[`docs/IMPLEMENTATION.md`](docs/IMPLEMENTATION.md).

## Commands

```bash
cabal build all                                  # build
cabal test all                                   # sample-driven tests
cabal -v0 run aoc2026 -- 1 1 test/days/day01/sample.txt   # day 1 part 1 on a file
echo "1\n2" | cabal -v0 run aoc2026 -- 1 2                # day 1 part 2 on stdin
```

## Shape

- `src/Aoc/Day.hs` — the day contract: `Day { dayNumber, dayPart1, dayPart2 :: Text -> Answer }`.
- `src/Aoc/Days/DayNN.hs` — one module per day, registered in `src/Aoc/Days.hs`.
- `test/days/dayNN/{sample.txt,expected.txt}` — the sample input and its answers, straight from the puzzle.
- `inputs/` — real inputs, gitignored, fetched at run time. Never committed.

## Contributing

Two rules: a new day is `scripts/new-day.sh NN` then a module plus its fixtures, and `cabal test all` must be
green before anything is committed. `.pi/AGENTS.md` is the brief the agent works from; if the agent gets
something wrong twice, fix the brief, not the diff.
