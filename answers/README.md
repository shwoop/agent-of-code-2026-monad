# Encrypted answers

Each file holds the answers for one run: `dayNN-partP.age`, age-encrypted to a public key whose
private half never enters this repository. Committed ciphertext is safe to publish, which is what
lets the code repository be public without spoiling the puzzles.

## Reading them

```bash
age -d -i ~/.age/aoc.key answers/day01-part1.age
```

```
part 1: 30132480   (sample: 186276)
```

One line per answer the run computed, in the same shape the pull request used to show. The sample
value is included because it is the only way to see afterwards whether the sample matched.

## Writing them

The runner does this automatically in stage 8 when `AOC_ANSWER_RECIPIENT` is set:

```bash
printf 'part 1: %s\n' "$answer" | scripts/record-answers.sh 1 1
```

`AOC_ANSWER_RECIPIENT` is a repository **variable**, not a secret: a public key is public, and making
it a variable means anyone auditing the repository can see which key the ciphertext is for. The
Decrypt key lives at `~/.age/aoc.key` on the operator's machine and is never backed up into git.

## If encryption is unavailable

When `AOC_ANSWER_RECIPIENT` is unset or `age` is missing, the runner puts the values in the pull
request body instead, exactly as before. That is the correct behaviour for a private repository;
`docs/runbook.md` says how to tell which mode a run used.
