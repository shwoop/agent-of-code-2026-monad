# Issue fixtures

Rendered bodies of the issue form, used to test `scripts/parse-issue.sh` without touching GitHub.
Each block is what GitHub actually produces: one `### <label>` heading per field, a code fence
around `render: text` fields, and `_No response_` for an empty optional field.

Run them with:

```bash
scripts/parse-issue.sh --from-file docs/fixtures/issue-good-day07.md --issue 7 --work /tmp/aoc/7
```

## Good: day 7, part both

````markdown
### Day

7

### Part

both

### Puzzle URL

https://adventofcode.com/2026/day/7

### Puzzle statement

The crabs are back, and this time they brought lanternfish.

For example, given `1+2*3` the answer is `9`.

### Sample input

```
1
2
3
4
5
```

### Sample answers

1: 5
2: 15

### Notes for the agent

_No response_
````

## Bad: missing the machine header

Days were pasted as prose, so there is no `### Day` section to parse.

````markdown
### Part

1

### Puzzle statement

Solve day 4 please.

### Sample input

```
a
```

### Sample answers

1: 1
````

### Expected failure

`missing '### Day' section — was this issue created from the day template?`

## Bad: part is both but only part 1 has an answer

````markdown
### Day

4

### Part

both

### Puzzle statement

Something with grids.

### Sample input

```
..
```

### Sample answers

1: 1
````

### Expected failure

`part is both but sample answers is missing part 1 or part 2`

## Bad: malformed answers

````markdown
### Day

4

### Part

1

### Puzzle statement

Something with grids.

### Sample input

```
..
```

### Sample answers

part one is 1
````

### Expected failure

`sample answers are malformed; expected `PART: ANSWER` lines`
