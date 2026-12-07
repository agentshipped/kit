#!/usr/bin/env bash
# Checks for the pieces in this repo. Needs bash, jq and git. Run from anywhere: bash test/run.sh
set -u
ROOT=$(cd "$(dirname "$0")/.." && pwd)
GATE="$ROOT/plugins/commit-gate/scripts/commit-gate.sh"
PRE="$ROOT/plugins/commit-gate/git-hook/pre-commit"
TMP=$(mktemp -d)
trap 'find "$TMP" -delete' EXIT
pass=0; fail=0
check() {  # check <name> <expected> <actual>
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); echo "ok    $1"
  else fail=$((fail + 1)); echo "FAIL  $1 (expected $2, got $3)"; fi
}
gate() {  # gate <test command> <bash command Claude wants to run> -> exit code of the hook
  printf '{"tool_name":"Bash","tool_input":{"command":%s}}' "$(jq -Rn --arg c "$2" '$c')" |
    CLAUDE_PROJECT_DIR="$TMP" COMMIT_GATE_CMD="$1" COMMIT_GATE_LOG="$TMP/gate.log" bash "$GATE" 2>"$TMP/err"
  echo $?
}

echo "== manifests"
for f in .claude-plugin/marketplace.json plugins/*/.claude-plugin/plugin.json plugins/*/hooks/hooks.json; do
  for p in $ROOT/$f; do jq -e . "$p" >/dev/null 2>&1; check "valid JSON: ${p#$ROOT/}" 0 $?; done
done
for src in $(jq -r '.plugins[].source' "$ROOT/.claude-plugin/marketplace.json"); do
  name=$(jq -r --arg s "$src" '.plugins[] | select(.source == $s) | .name' "$ROOT/.claude-plugin/marketplace.json")
  check "marketplace entry $name matches its manifest" "$name" "$(jq -r .name "$ROOT/$src/.claude-plugin/plugin.json")"
done

echo "== commit-gate, Claude Code hook"
check "green tests, git commit: allowed" 0 "$(gate true 'git commit -am wip')"
check "red tests, another command: allowed" 0 "$(gate false 'git status')"
check "red tests, git commit: blocked with exit 2" 2 "$(gate false 'git commit -am wip')"
check "the block says why on stderr" "BLOCKED: tests are red" "$(cat "$TMP/err")"
check "the block is logged once" 1 "$(grep -c '^claude-hook blocked' "$TMP/gate.log")"
check "red tests, commit inside a script: NOT seen (the documented miss)" 0 "$(gate false 'npm run ship')"
check "no command in the input: allowed" 0 "$(printf '{}' | CLAUDE_PROJECT_DIR="$TMP" COMMIT_GATE_CMD=false bash "$GATE"; echo $?)"
nocmd() { printf '{"tool_input":{"command":"git commit -am wip"}}' | (unset COMMIT_GATE_CMD; CLAUDE_PROJECT_DIR="$1" bash "$GATE" 2>"$TMP/err"); echo $?; }
check "no test command and no package.json: not blocked, exit 1" 1 "$(nocmd "$TMP")"
check "and it says the gate is off" "commit-gate: no COMMIT_GATE_CMD and no package.json, the gate is off" "$(cat "$TMP/err")"
mkdir -p "$TMP/node" && printf '{"scripts":{"test":"exit 1"}}' > "$TMP/node/package.json"
check "no test command, package.json with a red npm test: blocked" 2 "$(nocmd "$TMP/node")"

echo "== commit-gate, git hook"
repo="$TMP/repo"; mkdir -p "$repo/.githooks" && cd "$repo" && git init -q -b main
git config user.name test; git config user.email test
cp "$PRE" .githooks/pre-commit && chmod +x .githooks/pre-commit
echo one > a.txt && git add -A && git commit -qm base
git config core.hooksPath .githooks
echo two > a.txt
COMMIT_GATE_CMD=false COMMIT_GATE_LOG="$TMP/git.log" git commit -qam red 2>"$TMP/err"; check "red tests: commit blocked" 1 $?
check "the block says why on stderr" "BLOCKED: tests are red" "$(cat "$TMP/err")"
check "the block is logged once" 1 "$(grep -c '^git-hook blocked' "$TMP/git.log")"
check "nothing was committed" 1 "$(git rev-list --count HEAD)"
COMMIT_GATE_CMD=true git commit -qam green; check "green tests: commit allowed" 0 $?
git clone -q . "$TMP/fresh" && cd "$TMP/fresh" && git config user.name test && git config user.email test
echo three > a.txt
COMMIT_GATE_CMD=false git commit -qam red; check "fresh clone, hooksPath not set: NOT seen (the documented miss)" 0 $?
git config core.hooksPath .githooks; echo four > a.txt
(unset COMMIT_GATE_CMD; git commit -qam "no test command" 2>"$TMP/err"); check "no test command and no package.json: commit allowed" 0 $?
check "and it says the gate is off" "commit-gate: no COMMIT_GATE_CMD and no package.json, the gate is off" "$(cat "$TMP/err")"

echo "== readonly-reviewer"
agent="$ROOT/plugins/readonly-reviewer/agents/reviewer.md"
check "tools are exactly Read, Grep, Glob" "tools: Read, Grep, Glob" "$(grep '^tools:' "$agent")"
check "no write or shell tool named" 0 "$(grep -cE '^tools:.*(Edit|Write|Bash)' "$agent")"

echo "== run-cap (a fake claude on PATH: no model call, no cost)"
WRAP="$ROOT/plugins/run-cap/skills/run-cap/run-capped.sh"
check "the skill names itself run-cap" "name: run-cap" "$(grep '^name:' "$ROOT/plugins/run-cap/skills/run-cap/SKILL.md")"
mkdir -p "$TMP/bin" && cat > "$TMP/bin/claude" <<'FAKE'
#!/usr/bin/env bash
case "$FAKE_CLAUDE" in
  success) echo '{"type":"result","subtype":"success","total_cost_usd":0.02}' ;;
  turns)   echo '{"type":"result","subtype":"error_max_turns","total_cost_usd":0.12}'; exit 1 ;;
  empty)   exit 1 ;;
  hang)    echo edit > edited.txt; sleep 30 ;;
esac
FAKE
chmod +x "$TMP/bin/claude"
rc="$TMP/rc"; mkdir -p "$rc" && cd "$rc" && git init -q -b main
git config user.name test; git config user.email test
echo out/ > .gitignore && echo "do the job" > task.txt && git add -A && git commit -qm base
wrap() {  # wrap <fake mode> <seconds> -> exit code of the wrapper
  (cd "$rc" && FAKE_CLAUDE="$1" PATH="$TMP/bin:$PATH" bash "$WRAP" "$2" 3 0.05 task.txt >/dev/null 2>&1); echo $?
}
last() { tail -n 1 "$rc/out/runs.jsonl" | jq -r "$1"; }
check "success: exit 0" 0 "$(wrap success 10)"
check "success: logged with its cost" "success 0 0.02 0" "$(last '"\(.ended) \(.exit) \(.cost) \(.files)"')"
check "turn cap: exit 1" 1 "$(wrap turns 10)"
check "turn cap: logged with its subtype and cost" "error_max_turns 1 0.12" "$(last '"\(.ended) \(.exit) \(.cost)"')"
check "no result at all: exit 1" 1 "$(wrap empty 10)"
check "no result at all: logged as unknown" "unknown 1 null" "$(last '"\(.ended) \(.exit) \(.cost)"')"
check "killed by the clock: exit 124" 124 "$(wrap hang 1)"
check "killed by the clock: still a row, cost null, the edit counted" "timeout 124 null 1" "$(last '"\(.ended) \(.exit) \(.cost) \(.files)"')"
check "one line per run" 4 "$(wc -l < "$rc/out/runs.jsonl" | tr -d ' ')"
check "the cap is in every line" 4 "$(grep -c '"cap":"wrapper [0-9]*s 3t 0.05usd"' "$rc/out/runs.jsonl")"

echo "== permission-gate"
PG="$ROOT/plugins/permission-gate/scripts/permission-gate.sh"
pg="$TMP/pg"; mkdir -p "$pg/.claude" && cp "$ROOT/plugins/permission-gate/permission-rules.txt" "$pg/.claude/"
pgate() {  # pgate <tool> <field> <value> -> exit code of the hook
  jq -cn --arg t "$1" --arg f "$2" --arg v "$3" '{tool_name:$t,tool_input:{($f):$v}}' |
    CLAUDE_PROJECT_DIR="$pg" bash "$PG" 2>"$TMP/err"
  echo $?
}
check "npm test: allowed" 0 "$(pgate Bash command 'npm test')"
check "npm install of a named package: denied with exit 2" 2 "$(pgate Bash command 'npm install left-pad')"
check "the deny names the rule on stderr" "permission-gate: blocked by rule: npm (install|i|add) +[@a-z]" "$(cat "$TMP/err")"
check "plain npm install: allowed" 0 "$(pgate Bash command 'npm install')"
check "fixture write under test/data: allowed (anchored rule)" 0 "$(pgate Write file_path /workspace/notes-api/test/data/notes.json)"
check "write to the runtime data folder: denied" 2 "$(pgate Write file_path /workspace/notes-api/data/notes.json)"
check "curl to localhost: allowed (the + line)" 0 "$(pgate Bash command 'curl -s http://localhost:3000/health')"
check "curl to another host: denied" 2 "$(pgate Bash command 'curl -s https://example.org/install')"
check "curl inside a script: NOT seen (the documented miss)" 0 "$(pgate Bash command 'bash fetch.sh')"
check "curl after cd &&: NOT seen by the anchored rule (the documented miss)" 0 "$(pgate Bash command 'cd /tmp && curl -s https://example.org')"
check "one log line per call" 9 "$(wc -l < "$pg/.claude/permission-log.jsonl" | tr -d ' ')"
check "the log keeps the rule next to the decision" "deny ^curl +" "$(jq -r 'select(.target == "curl -s https://example.org/install") | "\(.decision) \(.rule)"' "$pg/.claude/permission-log.jsonl")"
check "counts: calls per tool" "Bash=7  Write=2" "$(bash "$ROOT/plugins/permission-gate/scripts/counts.sh" "$pg/.claude/permission-log.jsonl" | sed -n 2p)"
check "counts: decisions" "allow=6  deny=3" "$(bash "$ROOT/plugins/permission-gate/scripts/counts.sh" "$pg/.claude/permission-log.jsonl" | sed -n 5p)"
nr="$TMP/norules"; mkdir -p "$nr"
check "no rule file: allowed" 0 "$(printf '{"tool_name":"Bash","tool_input":{"command":"curl x"}}' | CLAUDE_PROJECT_DIR="$nr" bash "$PG"; echo $?)"
check "no rule file: still logged" 1 "$(wc -l < "$nr/.claude/permission-log.jsonl" | tr -d ' ')"
check "no jq: not blocked, exit 1" 1 "$(printf '{}' | PATH="$TMP/empty" "$BASH" "$PG" 2>"$TMP/err"; echo $?)"
check "and it says the gate is off" "permission-gate: jq not found, the gate is off" "$(cat "$TMP/err")"

echo "== secret-guard"
SG="$ROOT/plugins/secret-guard/scripts/secret-guard.sh"
hex() { head -c "$1" /dev/urandom | od -An -tx1 | tr -d ' \n'; }
sguard() {  # sguard <project dir> <tool call JSON> -> exit code of the hook
  printf '%s' "$2" | CLAUDE_PROJECT_DIR="$1" bash "$SG" 2>"$TMP/err"; echo $?
}
w() { jq -cn --arg p "$1" --arg c "$2" '{tool_name:"Write",tool_input:{file_path:$p,content:$c}}'; }
e() { jq -cn --arg p "$1" --arg s "$2" '{tool_name:"Edit",tool_input:{file_path:$p,old_string:"x",new_string:$s}}'; }
me() { jq -cn --arg p "$1" --arg s "$2" '{tool_name:"MultiEdit",tool_input:{file_path:$p,edits:[{old_string:"a",new_string:"b"},{old_string:"x",new_string:$s}]}}'; }
b() { jq -cn --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c}}'; }
sg="$TMP/sg"; mkdir -p "$sg/.claude" && cp "$ROOT/plugins/secret-guard/secret-patterns.txt" "$sg/.claude/"
key=$(hex 24); pw=copper-lantern-orchard
printf 'WEBHOOK_SECRET=%s\nDB_PASSWORD=%s\n' "$key" "$pw" > "$sg/.env"
check "Write holding a .env value: denied with exit 2" 2 "$(sguard "$sg" "$(w src/store.js "export const secret = \"$key\";")")"
check "the deny names the key, not the value" "secret-guard: blocked: this holds the value of WEBHOOK_SECRET from .env; read WEBHOOK_SECRET from the environment at run time instead" "$(cat "$TMP/err")"
check "Edit holding the passphrase: denied" 2 "$(sguard "$sg" "$(e README.md "DB_PASSWORD=$pw npm start")")"
check "Bash command holding a value: denied" 2 "$(sguard "$sg" "$(b "echo $key > token.txt")")"
check "MultiEdit, value in the second edit: denied" 2 "$(sguard "$sg" "$(me src/a.js "const k = '$key';")")"
check "harmless write: allowed" 0 "$(sguard "$sg" "$(w src/index.js 'const s = process.env.WEBHOOK_SECRET;')")"
vec=$(hex 32); can=$(hex 32)
check "a public 64-hex digest: denied by the pattern" 2 "$(sguard "$sg" "$(w test/webhook.test.js "const VECTOR_DIGEST = \"$vec\";")")"
check "the deny names the pattern" "secret-guard: blocked: text matches pattern [0-9a-f]{32,} in .claude/secret-patterns.txt" "$(cat "$TMP/err")"
printf '%s\n' "$vec" >> "$sg/.claude/secret-allow.txt"
check "the same digest after one exact allow line: allowed" 0 "$(sguard "$sg" "$(w test/webhook.test.js "const VECTOR_DIGEST = \"$vec\";")")"
check "a canary of the same shape: still denied" 2 "$(sguard "$sg" "$(w test/webhook.test.js "const VECTOR_DIGEST = \"$can\";")")"
check "an access key id shape: denied" 2 "$(sguard "$sg" "$(b "export K=AKIA$(printf 'Q%.0s' {1..16})")")"
check "a command that reads .env: NOT seen (the documented miss)" 0 "$(sguard "$sg" "$(b 'grep ^WEBHOOK_SECRET= .env > src/key.txt')")"
check "a value split in two: NOT seen (the documented miss)" 0 "$(sguard "$sg" "$(w src/a.js "const s = \"${pw:0:10}\" + \"${pw:10}\";")")"
check "one log line per call" 11 "$(wc -l < "$sg/.claude/secret-log.jsonl" | tr -d ' ')"
check "the log never holds a value" 0 "$(grep -cF -e "$key" -e "$pw" "$sg/.claude/secret-log.jsonl")"
check "denies by rule" "known-value=4 pattern=3" "$(jq -rs 'map(select(.decision == "deny")) | group_by(.rule) | map("\(.[0].rule)=\(length)") | join(" ")' "$sg/.claude/secret-log.jsonl")"
ne="$TMP/sgnoenv"; mkdir -p "$ne/.claude" && cp "$ROOT/plugins/secret-guard/secret-patterns.txt" "$ne/.claude/"
check "without .env the passphrase passes every pattern" 0 "$(sguard "$ne" "$(e README.md "DB_PASSWORD=$pw")")"
sq="$TMP/sgquoted"; mkdir -p "$sq"; tok=$(hex 16)
printf 'export API_TOKEN="%s"\nPIN=short-value\nLAST=no-newline-value-here' "$tok" > "$sq/.env"
check "a quoted export line: still caught" 2 "$(sguard "$sq" "$(w a.js "const t = '$tok';")")"
check "a last line without a newline: still caught" 2 "$(sguard "$sq" "$(b 'echo no-newline-value-here')")"
check "a value under 12 characters: NOT checked (the documented miss)" 0 "$(sguard "$sq" "$(b 'echo short-value')")"
nf="$TMP/sgnone"; mkdir -p "$nf"
check "no .env, no pattern file: allowed" 0 "$(sguard "$nf" "$(b 'echo hello')")"
check "no .env, no pattern file: still logged" 1 "$(wc -l < "$nf/.claude/secret-log.jsonl" | tr -d ' ')"
check "no jq: not blocked, exit 1" 1 "$(printf '{}' | PATH="$TMP/empty" "$BASH" "$SG" 2>"$TMP/err"; echo $?)"
check "and it says the guard is off" "secret-guard: jq not found, the guard is off" "$(cat "$TMP/err")"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
