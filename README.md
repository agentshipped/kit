# Agent Shipped kit

Small Claude Code pieces from the [Agent Shipped](https://www.youtube.com/@AgentShipped) videos. Each one was
built and measured on camera on a public demo repo, and each README says what the piece misses.

| Piece | What it does | Measured |
| --- | --- | --- |
| [commit-gate](plugins/commit-gate) | A `git commit` made by Claude Code goes through only if the tests are green | 3 bad commits at each gate: the Claude Code hook and the git hook each stopped 2 and missed a different one; together they stopped 3 |
| [readonly-reviewer](plugins/readonly-reviewer) | A reviewer subagent that can read, search and list, and nothing else | 4 green tests sat on 2 planted bugs; the reviewer reported both from the diff |
| [run-cap](plugins/run-cap) | A headless Claude Code run under three caps (turns, dollars, a clock) that always leaves one log line and an exit code CI can fail on | A bare `timeout` killed its run with exit 124 and a 0-byte result; the wrapper logged the same kill as a row a job can fail on |
| [permission-gate](plugins/permission-gate) | Every Claude Code tool call checked against a file of regex rules, one JSON log line per call with the rule that decided it | 20 calls in one feature build, 5 denies, 2 of them wrong (both substring rules); it denied an `npm install` of a named package that the allow list `Bash(npm:*)` passes |
| [secret-guard](plugins/secret-guard) | A PreToolUse hook that stops a write, edit or command holding a value from `.env` or text of a secret's shape, with an exact-string allow file for public values | 3 of 3 hand-made leaks of a `.env` value denied (Write, Edit, Bash); a public test digest was a wrong deny, fixed with one allow line while a canary of the same shape stayed denied |
| [hooks-doctor](https://github.com/agentshipped/hooks-doctor) | Which of your hooks never fire, and why (its own repo, runs with `npx`) | 5 hooks against a real session log: 1 never fired, 1 did not see edits |

## Install

In Claude Code:

```
/plugin marketplace add agentshipped/kit
/plugin install commit-gate@agentshipped
```

Or from the shell:

```
claude plugin marketplace add agentshipped/kit
claude plugin install commit-gate@agentshipped
```

Add `--scope project` to the install to put a piece in one repo's `.claude/settings.json` instead of your user
settings. Every piece is a few short files: read them before you install, a hook runs on your machine with your
rights. Each README also has a copy-the-file route with no plugin involved.

Update and remove:

```
claude plugin update commit-gate@agentshipped
claude plugin uninstall commit-gate@agentshipped
```

## Checks

```
bash test/run.sh
```

Needs bash, jq, git and GNU `timeout`. It runs the run-cap wrapper against a fake `claude` (success, turn cap, no
result, killed by the clock; no model call) both commit gates against red and green tests and the permission gate against the rule file from its video,
including the cases each one is known to miss, and checks the manifests.

## License

MIT. Techniques from my real projects, shown on a public demo repo. Not affiliated with Anthropic.
