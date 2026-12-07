#!/usr/bin/env bash
command -v jq >/dev/null || { echo "secret-guard: jq not found, the guard is off" >&2; exit 1; }
cd "${CLAUDE_PROJECT_DIR:-$PWD}" || exit 0
mkdir -p .claude
in=$(cat)
tool=$(jq -r '.tool_name // "?"' <<<"$in")
target=$(jq -r '.tool_input.file_path // "bash"' <<<"$in")
text=$(jq -r '[.tool_input.content, .tool_input.new_string, .tool_input.command, (.tool_input.edits[]?.new_string)] | map(select(. != null)) | join("\n")' <<<"$in")
log() { jq -nc --arg t "$tool" --arg g "$target" --arg d "$1" --arg r "$2" '{tool:$t,target:$g,decision:$d,rule:$r}' >> .claude/secret-log.jsonl; }
while IFS='=' read -r k v || [ -n "$k" ]; do
  k=${k#export }; v=${v%$'\r'}; v=${v#[\"\']}; v=${v%[\"\']}
  [ "${#v}" -ge 12 ] || continue
  if grep -qF -- "$v" <<<"$text"; then
    log deny known-value
    echo "secret-guard: blocked: this holds the value of $k from .env; read $k from the environment at run time instead" >&2
    exit 2
  fi
done < <(grep -v '^[[:space:]]*#' .env 2>/dev/null)
clean=$text
while IFS= read -r a || [ -n "$a" ]; do
  a=${a%$'\r'}; [ -n "$a" ] && [ "${a:0:1}" != "#" ] && clean=${clean//"$a"/}
done < <(cat .claude/secret-allow.txt 2>/dev/null)
while IFS= read -r p || [ -n "$p" ]; do
  p=${p%$'\r'}; [ -n "$p" ] && [ "${p:0:1}" != "#" ] || continue
  if grep -qE -- "$p" <<<"$clean"; then
    log deny pattern
    echo "secret-guard: blocked: text matches pattern $p in .claude/secret-patterns.txt" >&2
    exit 2
  fi
done < <(cat .claude/secret-patterns.txt 2>/dev/null)
log allow none
exit 0
