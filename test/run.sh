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
for f in .claude-plugin/marketplace.json plugins/*/.claude-plugin/plugin.json plugins/commit-gate/hooks/hooks.json; do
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

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
