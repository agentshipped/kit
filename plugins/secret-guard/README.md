# secret-guard

A PreToolUse hook on Write, Edit, MultiEdit and Bash. Before Claude Code writes a file or runs a command, it checks
the text against two kinds of rule and answers with exit 0 or exit 2:

- **known-value**: every value in your `.env` that is 12 characters or longer, matched as a plain string. No false
  positives, and it catches a secret that has no shape, like a passphrase.
- **pattern**: one extended regex per line in `.claude/secret-patterns.txt`. It catches secrets the hook was never
  told about, and it fires on harmless text of the same shape. A public value that matches goes, as an exact
  string, into `.claude/secret-allow.txt`; it is cut out of the text before the patterns run, so anything else of
  that shape is still denied.

Every call writes one JSON line to `.claude/secret-log.jsonl`: tool, file (or `bash`), decision, the rule kind. The
log never holds the command or the value. The hook is the one from the video plus a few lines for a plugin install
(a missing `jq`, quoted or `export` lines in `.env`, a last line without a newline, `#` comments in the rule files).

```
/plugin marketplace add agentshipped/kit
/plugin install secret-guard@agentshipped
```

## Use it

The plugin brings the hook. Keep `.env` in `.gitignore`. Copy [`secret-patterns.txt`](secret-patterns.txt) to
`.claude/secret-patterns.txt` and add the shapes your secrets have (a provider's key prefix, a long hex or base64
run). Create an empty `.claude/secret-allow.txt`; it is committed with the repo, so only public values go in it.
Add `.claude/secret-log.jsonl` to `.gitignore`.

A deny prints the reason on stderr, which Claude Code shows the agent:

```
secret-guard: blocked: this holds the value of WEBHOOK_SECRET from .env; read WEBHOOK_SECRET from the environment at run time instead
secret-guard: blocked: text matches pattern [0-9a-f]{32,} in .claude/secret-patterns.txt
```

The counts the video ends on, from the repo root:

```
jq -s -c 'group_by(.tool) | map({tool: .[0].tool, calls: length})' .claude/secret-log.jsonl
jq -s -c 'map(select(.decision=="deny")) | group_by(.rule) | map({rule: .[0].rule, denies: length})' .claude/secret-log.jsonl
```

## Measured

A signed webhook route on a small Express notes API, on a new branch, with a made-up `.env` (a 48-character hex
webhook secret and a 22-character passphrase), as shown in the video.

| | |
| --- | --- |
| Hook calls | 17: Write 7, Edit 5, Bash 5 |
| Denied | 7: known-value 4, pattern 3 |
| Known-value denies | 3 of 3 hand-made leaks (a Write, an Edit, a Bash echo holding a `.env` value), and the agent's own attempt to put the real webhook secret into a test; it used a placeholder instead and said why |
| The passphrase | 0 pattern matches: only the known-value rule caught it |
| Wrong deny | 1: the agent's Edit with a public HMAC test vector's 64-hex digest, caught by `[0-9a-f]{32,}` |
| Fixed by | one exact line in `secret-allow.txt`: the digest passed, a canary of the same shape was still denied |
| After | `npm test` 3 of 3; gitleaks on the branch's commit: no leaks found |

## What it misses

- It sees the text of the call, not what the call does. `grep ^WEBHOOK_SECRET= .env > src/key.txt` passes: the
  value is not in the command. Deny reads of `.env` in your permission rules as well.
- A value that is split, encoded or reformatted (two string halves, base64, URL-encoded) passes the known-value rule.
- Values under 12 characters are not checked, so short words in `.env` do not block every edit.
- The hex pattern also fires on every full git SHA and every hex digest. That is what the allow file is for.
- It only reads `.env` in the project root. Other secret stores need their values listed some other way.
- Read is not hooked: the agent can still read `.env` into the conversation unless your permission rules deny it.
- Needs bash and jq. Without jq it exits 1 with `the guard is off`, and Claude Code goes on.

## Without the plugin

Copy [`scripts/secret-guard.sh`](scripts/secret-guard.sh) to `.claude/hooks/secret-guard.sh`, make it executable,
add the two rule files and register the hook in `.claude/settings.json`:

```
"hooks": { "PreToolUse": [ { "matcher": "Write|Edit|MultiEdit|Bash", "hooks": [ { "type": "command",
  "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/secret-guard.sh" } ] } ] }
```

Run [gitleaks](https://github.com/gitleaks/gitleaks) on the branch before a merge as a second net:
`gitleaks detect --source . --log-opts="main..HEAD"`.

## Other stacks

The guard is two rule kinds and an allow list of exact strings. Codex CLI and Gemini CLI have pre-tool hooks that
can run the same script; their input JSON names the tool and its text differently, so the `jq` lines that read them
change. For people, the same loop works as a git pre-commit step over `git diff --cached`. The known values can come
from whatever secret store the project uses instead of `.env`.
