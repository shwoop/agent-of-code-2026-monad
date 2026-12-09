# GitHub setup

What has to be true in the repository for the workflows to work. Commands assume `gh` is
authenticated and run from the repo root.

## Already done

- Private repository `shwoop/agent-of-code-2026-monad` (Advent of Code asks that puzzle text and
  personal inputs are not published, and both pass through issues and fixtures).
- Eight `aoc:*` labels, created by `scripts/setup-labels.sh`. Model overrides use ad-hoc
  `model:<openrouter-id>` labels, which are not managed by that script.
- `main` is the only long-lived branch; the workflows reference `origin/main`.

## 1. Secrets

```bash
gh secret set OPENROUTER_API_KEY   # the only paid dependency
gh secret set AOC_SESSION          # cookie value only, not the whole header line
gh secret set AOC_BOT_TOKEN        # see step 2
gh secret set LANGFUSE_PUBLIC_KEY
gh secret set LANGFUSE_SECRET_KEY
gh secret set LANGFUSE_BASE_URL    # https://cloud.langfuse.com, or your region
gh secret set TYPESAFE_API_KEY     # optional; absent means triage is skipped
```

`AOC_SESSION` is **required**: the statement is fetched at run time instead of living in the issue,
so without the cookie there is no task at all. Keep it fresh through December — when it expires, runs
stop at stage 4 with a message saying so, and nothing is spent on a model.
and still produces a reviewable pull request.

## 1a. Answer encryption (what makes a public repository possible)

Generate a key on your machine. It never enters the repository, and `answers/README.md` explains the
file format:

```bash
age-keygen -o ~/.age/aoc.key          # private half; back this up, it is the only way to read
age-keygen -y ~/.age/aoc.key          # prints the age1... recipient
gh variable set AOC_ANSWER_RECIPIENT --body age1...
```

A **variable**, not a secret: a public key is public, and a variable is auditable. Stage 8 then commits
`answers/dayNN-partP.age` and the pull request body carries only the path and the decrypt command.

It is effectively **required**: a CI run with no recipient fails rather than print the answer, and a
local run prints it to your terminal only. There is no code path that writes an answer into a pull
request.

## 2. The bot token (not optional)

Pull requests opened with the workflow's own `GITHUB_TOKEN` **do not trigger workflows**. Without a
separate token, the agent's PR never runs `ci.yml`, so it never gets a build check and never becomes
mergeable under branch protection.

Fine-grained personal access token, scoped to this one repository:

- Contents: read and write (push branches)
- Issues: read and write (labels, comments)
- Pull requests: read and write (open and edit PRs)
- Metadata: read (mandatory)

Store it as `AOC_BOT_TOKEN`. The workflows fall back to `github.token` when the secret is missing,
so a fresh clone still runs — it just cannot get checks on its own PRs.

## 3. Branch protection on `main`

```bash
REPO=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
gh api -X PUT "repos/$REPO/branches/main/protection" --input - <<'JSON'
{
  "required_status_checks": {
    "strict": true,
    "contexts": ["build"]
  },
  "enforce_admins": false,
  "required_pull_request_reviews": null,
  "restrictions": null,
  "allow_force_pushes": false,
  "allow_deletions": false
}
JSON
```

`build` is the job name in `ci.yml`. The agent pushes branches, never `main`, so this costs nothing
and prevents a bad merge.

## 4. Optional: a spending gate

If you want a human click before every model call:

```bash
gh api -X PUT "repos/$REPO/environments/aoc-agent" --input - <<'JSON'
{ "deployment_branch_policy": null }
JSON
```

then add required reviewers in the UI (Settings → Environments → aoc-agent) and add
`environment: aoc-agent` to the `solve` job in `agent.yml`. Note that a required review makes the
`aoc:ready` label asynchronous: the run waits for you.

## 5. Verifying without spending money

Both workflows accept a manual dispatch with a `stage_max` input, which stops the runner early.
Useful after changing the toolchain:

```bash
# parse -> claim -> branch -> scaffold -> input, then stop: no model call
gh workflow run agent.yml -f issue=<N> -f stage_max=4
# the same for a revise run, on an issue that already has an open PR
gh workflow run agent.yml -f issue=<N> -f stage_max=5 -f revise=true
```

Stages: 0 parse, 1 guard, 2 branch, 3 scaffold, 4 input, 5 feedback, 6 agent, 7 verify,
8 answers, 9 commit, 10 pr, 11 report.

Both entry points are the same workflow and the same job: solving and revising are the same pipeline
(`agent-run.sh --revise`), and a second workflow listening to `issues: labeled` would create a second
run for every label event without ever doing work.

## 6. Re-running a failed issue

A failed run leaves `aoc:claimed` in place on purpose: money must not be spent twice without a human
looking at the log first.

```bash
scripts/requeue-issue.sh <N>     # clears claim/failed labels, leaves a comment
gh issue edit <N> --add-label aoc:ready
```

The artifact `agent-run-<N>` on the failed run holds `run.log`, `pi-events.jsonl` and the brief.
`scripts/requeue-issue.sh` does not delete the remote branch — delete it if you want a clean start:

```bash
git push origin --delete aoc/day07-issue1
```

## 7. Optional: the pinned image, and what it costs in Actions minutes

`agent.yml` currently uses `haskell-actions/setup`, which is roughly a minute of toolchain work per run
(plus the `~/.cabal/store` restore). To pin the whole environment instead:

1. Dispatch the image once: `gh workflow run image.yml -f tag=1`. The first build is ~20 minutes.
2. Add one line to the `solve` job in `agent.yml`:

   ```yaml
       container: ghcr.io/shwoop/aoc-agent:1
   ```

3. Delete the `haskell-actions/setup` and `Install pi` steps — the image has both, plus `git-ai`, `gh`
   and a warmed cabal index.

On Actions minutes: **nothing in the current workflows builds an image**, so no per-run time goes to
Docker today. `image.yml` is manual-dispatch only, and it caches layers with
`cache-from/cache-to: type=gha`, so bumping the pi version rebuilds in seconds instead of re-running the
20-minute ghcup/GHC install. Pushing to GHCR costs no Actions minutes; pulling a pinned tag costs a few
seconds on the runner, which is less than the toolchain setup it replaces.

## 8. Publishing, and what must not be pushed

Before flipping visibility, three things leak puzzle text or answers through places that are not the
git tree:

1. **Artifacts** hold `brief.md` (the statement) and answer output. Delete them:
   `for id in $(gh api repos/:owner/:repo/actions/artifacts --jq '.artifacts[].id'); do gh api -X DELETE repos/:owner/:repo/actions/artifacts/$id; done`
2. **Pushed git-ai notes** (`refs/notes/ai`) contain prompts. The runner now keeps them local unless
   `AOC_PUSH_NOTES=1`; delete any that are already on the remote with
   `git push origin :refs/notes/ai :refs/notes/ai-remote/origin`.
3. **Issues and pull requests** are not git. A pasted statement, or a pull request diff that adds a
   sample fixture, stays readable on a public repository forever.

The run log no longer contains answer values when `AOC_ANSWER_RECIPIENT` is set, because a public
repository's workflow logs are readable by anyone.
