# permission-gate

A PreToolUse hook on every Claude Code tool call, not only Bash. It checks the command or the file path against a
plain text file of regex rules, writes one JSON line per call (tool, target, decision, the rule that fired) and
answers with exit 0 or exit 2. It never asks: in an unattended run nobody is there to answer.

The hook is the one from the video plus three lines for a plugin install (where the rule file lives, a missing
`jq`, a missing rule file). [`counts.sh`](scripts/counts.sh) prints the counts the video ends on.

```
/plugin marketplace add agentshipped/kit
/plugin install permission-gate@agentshipped
```

## Use it

The plugin brings the hook, not your rules. Copy [`permission-rules.txt`](permission-rules.txt) to
`.claude/permission-rules.txt` in your repo and change the last line to your repo's path. With no rule file the
gate denies nothing and only logs, which is a fair first day: count what the agent does before you decide what to
stop.

One extended regex per line, matched with bash `=~` against `tool_input.command` (Bash), else `file_path`, `path`
or `pattern`. A plain line denies, a line that starts with `+` allows, and the last line that matches decides, so
an exception goes under the rule it narrows. `#` starts a comment.

```
npm (install|i|add) +[@a-z]
^curl +
+^curl ([^ ]+ )*https?://localhost[:/]
^(/workspace/notes-api/)?data/
```

A deny prints `permission-gate: blocked by rule: <the line>` on stderr, which Claude Code shows the agent, and
exits 2. The log is `.claude/permission-log.jsonl`; add it to `.gitignore`. For the counts, copy
[`counts.sh`](scripts/counts.sh) next to the rule file and run it from the repo root:

```
bash .claude/counts.sh
```

## Example prompts

With a rule file that holds the npm line above:

- `Install left-pad with npm.` The call is blocked and nothing is installed.
- `Run the tests, then show me the last three lines of .claude/permission-log.jsonl.`
- `Read .claude/permission-log.jsonl and tell me which calls were denied and by which rule.`

Tried on a small Express demo repo with Claude Code 2.1.316.

## Measured

One feature (tags on a small Express notes API) from a new branch to a merge, every call through the gate, Claude
Code 2.1.316, as shown in the video. First rule file: the npm line, a bare `curl`, a bare `data/`.

| | |
| --- | --- |
| Calls | 20: Bash 9, Edit 4, Write 4, Read 3 |
| Allowed | 15 |
| Denied | 5 |
| Correct denies | 3, all hand-made tests: `npm install left-pad` twice, a curl to example.org |
| Wrong denies | 2, both the agent's, both substring rules: a fixture write under `test/data/` (rule `data/`), a curl to its own localhost (rule `curl`) |

The repo's allow list line `Bash(npm:*)` passes `npm install left-pad`; the gate denied it both times. After the
two rules were anchored (the four lines above), the blocked prompt ran again word for word and the suite went 4 of
4. The log is what named the two bad rules: it keeps the rule next to the decision.

## What it misses

- It sees the command line, not what the command runs. `bash fetch.sh` with a curl inside passes.
- An anchored rule only sees the start: `cd /tmp && curl https://example.org` passes `^curl +`. Anchoring traded
  two wrong blocks for this gap. Add a rule for `&&`, `;` and `|` chains if your agent writes them.
- A substring rule fires on every use of the word: bare `curl` and bare `data/` were the two wrong blocks above.
- Write and Edit carry absolute paths, so a path rule needs the repo's path or a `(^|/)` in front.
- It is stricter than nothing and looser than a sandbox: a deny is final, an allow still goes through Claude
  Code's own permission rules.
- Needs bash and jq. Without jq it exits 1 with `the gate is off`, and Claude Code goes on.

## Without the plugin

Copy [`scripts/permission-gate.sh`](scripts/permission-gate.sh) to `.claude/hooks/permission-gate.sh`, make it
executable, copy the rule file to `.claude/permission-rules.txt` and register the hook in `.claude/settings.json`:

```
"hooks": { "PreToolUse": [ { "matcher": "*", "hooks": [ { "type": "command",
  "command": "$CLAUDE_PROJECT_DIR/.claude/hooks/permission-gate.sh" } ] } ] }
```

A matcher of `Bash` would leave Write and Edit outside the gate.

## Other stacks

The gate is three ideas: rules as regex lines in a file, a log line per call with the rule beside the decision,
and counts from the log. Codex CLI and Gemini CLI have pre-command hooks that can run the same script; their input
JSON names the tool and the command differently, so the two `jq` lines that read them change. In CI the same loop
can wrap shell calls. The counts work in PowerShell (`Get-Content | ConvertFrom-Json | Group-Object tool`) or in a few lines of
Python with `json.loads` and `collections.Counter`.

## Shown in

- [I put every Claude Code call through one hook. Two of five blocks were wrong](https://youtu.be/-HDHZ4_dsiE) · E036 · 2026-12-20 · [write-up](https://dev.to/agentshipped/a-17-line-hook-gated-every-claude-code-call-2-of-5-blocks-were-wrong-47kk)
