# The pi runner

The whole agent is one `pi` invocation. This is what it looks like, why each flag is there, and the five
things that cost real debugging time.

## The invocation

`run_pi` in `scripts/agent-run.sh`, expanded for a CI run of issue 3:

```bash
timeout 25m pi --print --mode json \
  --provider openrouter \
  --model deepseek/deepseek-v4.1-flash-1017 \
  --thinking high \
  --tools read,bash,edit,write,grep,find,ls \
  --approve \
  --session-id aoc-3 \
  --agent-dir /tmp/aoc/3/pi-agent \
  @/tmp/aoc/3/brief.md \
  'Solve the task described in the attached brief. Follow .pi/AGENTS.md exactly. ...'
```

## Flag by flag

| Flag | Why it is there |
|---|---|
| `--print` | One-shot: run, answer, exit. Without it pi opens the TUI unless stdout is redirected, which is too implicit to rely on |
| `--mode json` | Emits JSONL events to stdout. This is the only trustworthy record of what happened: turns, tool calls, usage, provider errors |
| `--provider` / `--model` | Explicit so a stray local default cannot change what CI runs. The default id is the one that answers on this account |
| `--thinking high` | AoC puzzles reward reading the statement carefully; the cost of a wrong parse is a whole rerun |
| `--tools` | A *replacement* allowlist, not an addition. Seven tools, no `webfetch`, no `codemode`, no MCP |
| `--approve` | Print/JSON mode cannot show the project-trust prompt; without this `.pi/settings.json` and the plugins are silently skipped |
| `--session-id aoc-N` | Deterministic: every run for issue N shares one session id, so it is findable and resumable |
| `--agent-dir` | CI only. Hermetic config: no `~/.pi`, no inherited extensions, no sessions leaking between runs |
| `@brief.md` | `@path` is resolved from the repo root and prepended to the first prompt, so the puzzle never passes through a shell variable. When the issue carries no statement, stage 4 appends the fetched text to this file, so the agent still reads one document |
| Final string | The standing instruction. `.pi/AGENTS.md` is loaded automatically as a project context file; this adds the task-level constraint |

## Modes

The script has one code path with two differences, both about credentials and state living somewhere
safe:

| | `local` | `ci` |
|---|---|---|
| Agent directory | `~/.pi/agent` (your stored provider auth) | `$WORK/pi-agent` (fresh, hermetic) |
| Credentials | Whatever you logged in with | `OPENROUTER_API_KEY` from secrets |
| Session across runs | Survives, so a revise run can resume | Fresh; a revise run is a new conversation with the diff and the feedback |
| Worktree afterwards | Restored to the branch you started on | Irrelevant, the runner is thrown away |

## Model selection

The default is `deepseek/deepseek-v4.1-flash-1017:floor`. `:floor` is OpenRouter provider routing: use the
cheapest endpoint that serves the model. Same prompt, measured on this account:

| Model id | Cost |
|---|---|
| `deepseek/deepseek-v4.1-flash-1017` | $0.000274 |
| `deepseek/deepseek-v4.1-flash-1017:floor` | **$0.000093** |

Two costs come with it, both understood:

- **No metadata.** pi prints `Model "…:floor" not found for provider "openrouter". Using custom model
  id`, so it does not know the context window or thinking capabilities. Token counts and cost still come
  from the provider (`totalFromProvider: true`), so reporting is unaffected; `--thinking high` may have
  less effect than on a known model.
- **The cheapest upstream is occasionally wrong.** The undated `deepseek/deepseek-v4.1-flash` answers 400
  from CoreWeave. Stage 6 therefore makes exactly one retry on `PI_MODEL_FALLBACK` (default: the plain
  dated id), and only for provider errors — a timeout or a bad flag would fail identically twice. This
  was verified end to end: the 400 path logged the retry and then solved in 11 turns for $0.0036.

Override with `PI_MODEL`. An issue labelled `aoc:hard` switches to `PI_MODEL_HARD`.

## Sessions

Three different flags, and they are not interchangeable:

- `--session-id <id>` creates or reopens a session by id. Cannot be combined with `--continue`.
- `--session <id>` resumes an existing session. Fails if it does not exist.
- `--continue` resumes the most recent session for the working directory. Cannot be combined with
  `--session-id` — the first attempt at revise did exactly that and pi rejected it outright.

The runner uses `--session aoc-N` for a local revise (which can resume) and `--session-id aoc-N`
everywhere else (which must work even when nothing exists yet).

## The tool allowlist

| Tool | Used for |
|---|---|
| `read`, `write`, `edit` | The module itself |
| `bash` | `cabal build`, `cabal test`, `git status`, `ls` |
| `grep`, `find`, `ls` | Navigating a repository it has not seen before |

Deliberately absent: web access (no need, and it is the obvious exfiltration path) and every MCP tool.
The agent still has network through `bash`; the allowlist shrinks the model's declared surface rather
than pretending to sandbox it.

`codemode` deserves its own paragraph, because it is genuinely useful and this is a judgement call. It
runs JavaScript that calls the other tools, so a model can batch parallel calls and filter large output
before it reaches the context window — a real saving on big repositories. It is off here because:

- a one-module Haskell task has almost nothing to parallelise; the loop is edit → `cabal test` → edit;
- it lets the model reach tools without naming them, which weakens the allowlist as a *reviewable
  contract* between the harness and the model — the thing you read to know what a run can do;
- every extra mechanism is another way for a CI run to fail in a mode you have to debug from an
  artifact.

If a day ever needs bulk grepping across many files, `--tools +codemode` is a one-line experiment, and
`doc`-level output filtering is where it would pay off first.

## Reading the event stream

The runner parses `pi-events.jsonl` three times, and each parse is load-bearing:

```bash
# turns
jq -rs '[.[] | select(.type == "turn_start")] | length' "$WORK/pi-events.jsonl"

# cost: the authoritative per-response figure, summed
jq -rs '[.[] | select(.type == "message_end" and .message.role == "assistant")
               | (.message.usage.cost.total // 0)] | add // 0' "$WORK/pi-events.jsonl"

# provider errors: the thing the exit code does not tell you
jq -rs '[ .[] | select(.type == "message_end" and .message.role == "assistant")
        | select(.message.stopReason == "error")
        | (.message.errorMessage // "unknown provider error") ] | unique | join("; ")' \
  "$WORK/pi-events.jsonl"
```

`usage.cost.total` is what pi computed from the provider's own numbers (`totalFromProvider: true`), so
it matches the Langfuse generation rather than being a second estimate.

## The five gotchas

1. **`pi` exits 0 when the provider rejects every request.** A 400 from one upstream produced a clean
   exit and an empty answer. Success is judged from the stream only.
2. **`deepseek/deepseek-v4.1-flash` 400s from one of its upstreams.** The dated id
   (`…-1017`) answers. The default in `scripts/agent-run.sh` is the one that works, and the comment
   says why.
3. **`--session-id` + `--continue` is an error, not a preference.** Hence `--session` for local revise.
4. **`--agent-dir` means no stored auth.** A hermetic run needs `OPENROUTER_API_KEY`; this is why a
   local run without the variable looks like an auth failure rather than a config one.
5. **`timeout` is coreutils and absent on macOS.** The runner falls back to no timeout locally; CI
   relies on the 45-minute job limit as the outer bound.

## Tracing

The official plugin is installed into the *effective* agent directory rather than passed with
`-e npm:...`, so a network blip costs the trace, not the run:

```bash
pi --agent-dir "$WORK/pi-agent" install npm:@langfuse/pi-observability-plugin@0.1.2
```

Credentials come from `LANGFUSE_PUBLIC_KEY` / `LANGFUSE_SECRET_KEY` / `LANGFUSE_BASE_URL`, environment
label defaults to `aoc-agent`, and `AOC_TRACE=0` disables it. After the run,
`scripts/langfuse-link.sh` resolves the newest trace in that environment since the run started and
returns a UI URL for the PR body. It is best-effort by design: no keys, no match, or an API error all
mean "no link", exit 0.

## The fast local loop

A local run *is* the CI run: same script, same stages, same gates. It differs only in using your
`~/.pi/agent` credentials and in restoring your branch afterwards.

```bash
# 1. intake only: parse, claim, scaffold, fetch. No model, no writes (--dry-run).
scripts/agent-run.sh 3 local --dry-run --stage-max 4

# 2. replay the exact prompt for a fraction of a cent.
pi --print --approve @/tmp/aoc/3/brief.md "Summarise the task in 3 lines"

# 3. the whole thing: branch, agent, gates, commit, push, PR.
scripts/agent-run.sh 3 local
```

Step 3 on a toy day costs about $0.001; the earlier real run on the fake day took 5 turns and $0.0014.
That is cheap enough to iterate against instead of pushing and waiting for a runner.

## Debugging one run

```bash
# what does the agent actually get?
jq -r .day,.part /tmp/aoc/3/aoc.json && less /tmp/aoc/3/brief.md

# replay the exact prompt without spending a token
pi --print --approve --tools read "@/tmp/aoc/3/brief.md" "Summarise the task in 3 lines"

# intake only, no model, no writes
scripts/agent-run.sh 3 local --dry-run --stage-max 4

# what did the last run actually do?
jq -r 'select(.type=="tool_execution_start") | .toolName + " " + (.args|tostring)[0:80]' \
  /tmp/aoc/3/pi-events.jsonl | head
```

The `agent-run-<N>` artifact on a failed GitHub run holds the same files, so a CI failure is debuggable
without re-running it.
