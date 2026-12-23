# commit-gate

A `git commit` made by Claude Code goes through only if the tests are green.

It is a PreToolUse hook on the Bash tool. When the command contains `git commit`, the hook runs your test command.
If the tests fail it exits 2: Claude Code does not run the commit and Claude reads `BLOCKED: tests are red`.

```
/plugin marketplace add agentshipped/kit
/plugin install commit-gate@agentshipped
```

Needs bash and jq. As a user-scope plugin it is on in every project; `--scope project` on
`claude plugin install` keeps it to one repo.

## The test command

The default is `npm test`, used when the project has a `package.json`. For anything else set `COMMIT_GATE_CMD`,
for example in the project's `.claude/settings.json`:

```json
{ "env": { "COMMIT_GATE_CMD": "pytest -q" } }
```

With no `COMMIT_GATE_CMD` and no `package.json` the hook does not block: it exits 1 and says the gate is off.
Set `COMMIT_GATE_LOG` to a file path to get one line per blocked commit.

## Example prompts

- `Commit the current changes with the message "Describe where notes are kept".` Tests green: the commit goes through.
- `Create test/tags.test.js with a test for GET /notes?tag=work. The filter does not exist yet. Then commit it, and stop if the commit is blocked.` The test is red: the commit is blocked.
- `Implement the tag filter so test/tags.test.js passes, then commit.` Green again: the commit goes through.

Tried on a small Express demo repo with Claude Code 2.1.316.

## What it misses, and the other half

The hook reads the command text. Two kinds of commit never reach it:

- A commit made inside a script. `npm run ship` does not contain `git commit`, so the hook lets it through.
- A commit you type yourself, outside Claude Code.

A git `pre-commit` hook catches both, and misses something else: `core.hooksPath` is not cloned, so in a fresh
clone the hook file is on disk and switched off. In the video, one planted failing test and three bad commits went
at each gate. Each gate alone stopped 2 of 3 and missed a different one. Both together stopped 3 of 3.

The git half is in [`git-hook/pre-commit`](git-hook/pre-commit). It reads the same two variables:

```
mkdir -p .githooks
curl -fsSL https://raw.githubusercontent.com/agentshipped/kit/main/plugins/commit-gate/git-hook/pre-commit -o .githooks/pre-commit
chmod +x .githooks/pre-commit
git config core.hooksPath .githooks
```

To switch it on in every fresh clone of a Node repo, let install do it:

```
npm pkg set scripts.prepare="git config core.hooksPath .githooks"
```

Other stacks do the same from a Makefile target or `pre-commit install`.

## Without the plugin

Copy [`scripts/commit-gate.sh`](scripts/commit-gate.sh) to `.claude/hooks/commit-gate.sh` and register it in
`.claude/settings.json`:

```json
{
  "hooks": {
    "PreToolUse": [
      {
        "matcher": "Bash",
        "hooks": [{ "type": "command", "command": "bash \"$CLAUDE_PROJECT_DIR/.claude/hooks/commit-gate.sh\"" }]
      }
    ]
  }
}
```

Use one route, not both: the same hook in settings and in a plugin runs twice.

## Shown in

- [I sent six bad commits at two gates. Each one missed a different one](https://youtu.be/N3DSkDEnKEA) · E029 · 2026-11-29 · [write-up](https://dev.to/agentshipped/git-hook-vs-claude-code-hook-each-missed-a-different-commit-m7m)
