---
description: Set up secret-guard in this project. Creates the two rule files, keeps the log out of git, checks jq, and shows the guard deny a made-up secret. Runs only when you type /secret-guard:setup.
disable-model-invocation: true
---

# Set up secret-guard in this project

The plugin already brings the hook. Before every Write, Edit, MultiEdit and Bash call, Claude Code runs
`${CLAUDE_PLUGIN_ROOT}/scripts/secret-guard.sh`. This setup puts the files the hook reads into the project root,
then shows that it works. Do the steps in order and stop at the first one that fails.

**Never** print a value from `.env`, echo it, read it into the conversation or write it anywhere. To look at
`.env`, print only names and lengths:
`awk -F= '!/^[[:space:]]*#/ && NF > 1 {print $1, length($2)}' .env`

## 1. Check

- Run `command -v jq`. If jq is missing, the hook prints "the guard is off" and lets everything through. Tell the
  user how to install jq on their system and stop.
- Check for `.env` in the project root. If there is none, tell the user the known-value rule has nothing to check
  yet. The pattern rule still works without it.

## 2. Files

Create only the files that are missing. Never overwrite an existing one.

| File | What it does |
| --- | --- |
| `.claude/secret-patterns.txt` | One extended regex per line. If anything the agent writes or runs matches a line, the call is denied. Copy it from `${CLAUDE_PLUGIN_ROOT}/secret-patterns.txt`, which holds two lines: a long hex run and a cloud access key id. |
| `.claude/secret-allow.txt` | Exact public strings that may pass a pattern, such as a published test vector's digest. It starts empty. It is committed with the repo, so only public values go in it. |
| `.gitignore` | Must list `.env` and `.claude/secret-log.jsonl`. Add whichever is missing. The log holds one line per call (tool, file, decision, rule) and never the value. |

Next, add pattern lines for the secrets this project uses. Find them two ways: the names in `.env` (names only,
never values) and the project's dependencies, such as a payments SDK or a cloud SDK. For each one, add that
provider's documented key prefix as a regex. Show the user each line you add and say which secret it is for.

## 3. Prove it

Run the hook by hand, the way Claude Code calls it, on made-up text. The test value is built when the command runs,
so the command itself contains no secret-shaped text and the guard does not stop it:

```
H="${CLAUDE_PLUGIN_ROOT}/scripts/secret-guard.sh"
jq -nc --arg c "key = $(printf '%032d' 0)" '{tool_name:"Write",tool_input:{file_path:"canary.txt",content:$c}}' | bash "$H"; echo "exit $?"
jq -nc '{tool_name:"Write",tool_input:{file_path:"hello.txt",content:"hello"}}' | bash "$H"; echo "exit $?"
tail -n 2 .claude/secret-log.jsonl
```

Expected:

- The first call exits 2 and prints `blocked: text matches pattern`.
- The second call exits 0.
- The last two log lines say `deny` / `pattern`, then `allow` / `none`.

If the first call exits 0, the hook is not reading the pattern file. Check that `.claude/secret-patterns.txt` exists
and stop. Never use a real value from `.env` for this test.

If the plugin was installed in this session, tell the user to run `/reload-plugins` so the hook is live for their
next call.

## 4. Report

Tell the user, in plain words and one line each:

- which files you created and which were already there;
- what each file does;
- the two exit codes from step 3.

Then list what the guard does not see, from the plugin README's "What it misses". The guard does not hook Read, so
the agent can still read `.env`. Offer to add `Read(./.env)` to `permissions.deny` in `.claude/settings.json`. Add
it only if the user says yes.

To read the hook line by line, the way the video does: the kit repo has the same tour as `.tours/secret-guard.tour`
for the CodeTour extension in VS Code, and the plugin README's "Walk through it" section links each stop on
GitHub.
