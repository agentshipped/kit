# run-cap

A wrapper for a headless Claude Code run in CI, under three caps: the agent's own max turns and max budget, and a
clock outside it. Whatever ends the run, one JSON line lands in `out/runs.jsonl` and the script exits non-zero
unless the run succeeded. A run killed by the clock is a row in the log, not a blank result file.

The whole wrapper is [eighteen lines](skills/run-cap/run-capped.sh) of bash.

```
/plugin marketplace add agentshipped/kit
/plugin install run-cap@agentshipped
```

## Use it

Type `/run-cap:run-cap`, or ask Claude Code to add a capped headless run to the repo. The skill copies the wrapper
to `scripts/run-capped.sh`, checks that `out/` is ignored and that `timeout` and `jq` exist, and shows the CI step.
It does not run the wrapper: every run calls the model and costs money.

```
bash scripts/run-capped.sh SECONDS MAX_TURNS MAX_USD TASK_FILE
```

In a CI job the runner's own limit sits above it, as the backstop for the case where the wrapper itself hangs:

```
timeout-minutes: 15
run: bash scripts/run-capped.sh 600 40 2.00 task.txt
```

Exit 0 only when the result's `subtype` is `success`, 124 when the clock killed the run, 1 for anything else (turn
cap, budget cap, an error, no result). Each log line holds `cap`, `ended` (the subtype, or `timeout`), `exit`,
`cost` (`total_cost_usd`, null after a kill), `secs` and `files` (lines of `git status --short` after the run).

## Example prompts

- `/run-cap:run-cap`
- `Add a capped headless Claude Code run to this repo.`
- `Add run-cap to a GitHub Actions workflow in this repo: 10 minutes, 40 turns, 2 dollars, task in task.txt.`

Each one put an unchanged copy of the wrapper in `scripts/`, made it executable and added `out/` to `.gitignore`.
None of them ran it. Tried on a small Express demo repo with Claude Code 2.1.316.

## Measured

One task on a small Express demo repo, five runs, Claude Code 2.1.316, as shown in the video:

| Run | Ended | Exit | Cost (USD) | Files left changed |
| --- | --- | --- | --- | --- |
| `--max-turns 3` | error_max_turns | 1 | 0.1196 | 0 |
| `--max-budget-usd 0.05` | error_max_budget_usd | 1 | 0.0594 | 0 |
| bare `timeout 60` | killed, result file 0 bytes | 124 | none | 2 |
| wrapper, 90 s / 2 turns / 0.03 | error_max_budget_usd | 1 | 0.0625 | 0 |
| wrapper, 20 s / 40 turns / 2.00 | timeout | 124 | null | 1 |

The bare clock stopped its run and left nothing to read. Both wrapper runs left a line with a reason and an exit
code a job can fail on.

## What it misses

- The budget is checked between turns, not inside one, so a run can spend past it: the 3-cent run above cost 6.25
  cents.
- A kill leaves edits on disk (2 and 1 changed files above). Start every run from a clean checkout.
- After a kill there is no cost: Claude Code never wrote its result.
- `timeout` sends one termination signal. A process that ignores it keeps running; the runner's job limit is the
  backstop.
- Every failure exits 1, so the exit code alone does not say turns, budget or error. The `ended` field does.
- `out/` has to be ignored by git, or `files` counts the wrapper's own output.
- Needs bash, jq, git and GNU `timeout`. On macOS, coreutils installs it as `gtimeout`: change that one word.

## Without the plugin

Copy [`skills/run-cap/run-capped.sh`](skills/run-cap/run-capped.sh) to `scripts/run-capped.sh` in your repo and
add `out/` to `.gitignore`. That is the whole piece; the skill only does those steps for you.

## Other stacks

The three layers carry over to any headless agent and any CI: the agent's own turn and spend limits, a clock
outside it (GitHub Actions `timeout-minutes`, a GitLab job `timeout`, cron under `timeout`), and a wrapper that
turns every ending into a log line and an exit code. In Python that is `subprocess.run` with `timeout=`, a
`TimeoutExpired` branch that writes the line itself, `json.loads` of the output, and `sys.exit`.

## Shown in

- [I capped one Claude Code run three ways. The clock left an empty file](https://youtu.be/axH95W3ej9w) · E031 · 2026-12-13 · [write-up](https://dev.to/agentshipped/capping-a-claude-code-run-the-clock-left-an-empty-file-45lk)
