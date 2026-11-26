---
name: run-cap
description: Add a capped headless Claude Code run to this repo. Max turns and max budget as flags, a timeout clock around the call, and a wrapper that writes one JSON line per run and exits non-zero unless the run succeeded. Use when setting up claude -p in CI, cron or a script.
---
Add the run-cap wrapper to the current project.

1. Copy `run-capped.sh` from this skill's base directory to `scripts/run-capped.sh` in the project (create
   `scripts/` if needed) and make it executable. Copy it as it is; change it only when the user asks.
2. The wrapper writes `out/last.json` and `out/runs.jsonl`. Check that `out/` is ignored by git and add it to
   `.gitignore` if it is not, or the `files` count in every log line includes the wrapper's own output.
3. Check that `timeout` and `jq` are on PATH with `command -v`. On macOS `timeout` comes from coreutils as
   `gtimeout`: tell the user, do not edit the script without asking.
4. Show the CI step and agree the numbers with the user. The runner's own job limit sits above the wrapper as the
   backstop, for example in GitHub Actions:

   ```
   timeout-minutes: 15
   run: bash scripts/run-capped.sh 600 40 2.00 task.txt
   ```

5. Do not run the wrapper yourself to try it: every run calls the model and costs money.

Usage: `bash scripts/run-capped.sh SECONDS MAX_TURNS MAX_USD TASK_FILE`. Exit 0 only when the result subtype is
`success`, 124 when the clock killed the run, 1 for anything else. Each run appends one line to
`out/runs.jsonl`: cap, ended, exit, cost, secs, files.
