#!/usr/bin/env bash
command -v jq >/dev/null || { echo "permission-gate: jq not found, the gate is off" >&2; exit 1; }
if [[ -n "${CLAUDE_PROJECT_DIR:-}" ]]; then dir="$CLAUDE_PROJECT_DIR/.claude"; else dir="$(cd "$(dirname "$0")/.." && pwd)"; fi
mkdir -p "$dir"
rules="$dir/permission-rules.txt"
log="$dir/permission-log.jsonl"
in="$(cat)"
tool="$(jq -r '.tool_name // ""' <<<"$in")"
target="$(jq -r '.tool_input.command // .tool_input.file_path // .tool_input.path // .tool_input.pattern // ""' <<<"$in")"
decision=allow; rule=""
if [[ -f "$rules" ]]; then
while IFS= read -r line; do
  if [[ -z "$line" || "${line:0:1}" == "#" ]]; then continue; fi
  re="$line"; hit=deny
  if [[ "${line:0:1}" == "+" ]]; then re="${line:1}"; hit=allow; fi
  if [[ "$target" =~ $re ]]; then decision="$hit"; rule="$line"; fi
done < "$rules"
fi
jq -cn --arg t "$tool" --arg g "$target" --arg d "$decision" --arg r "$rule" '{tool:$t,target:$g,decision:$d,rule:$r}' >> "$log"
if [[ "$decision" == deny ]]; then echo "permission-gate: blocked by rule: $rule" >&2; exit 2; fi
exit 0
