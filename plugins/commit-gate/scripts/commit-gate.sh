#!/usr/bin/env bash
# PreToolUse hook for the Bash tool: a `git commit` goes through only if the tests are green.
#   COMMIT_GATE_CMD  the test command (default: npm test, when the project has a package.json)
#   COMMIT_GATE_LOG  a file that gets one line per blocked commit (off unless set)
command -v jq >/dev/null 2>&1 || { echo 'commit-gate: jq not found, the gate is off' >&2; exit 1; }
cmd=$(jq -r '.tool_input.command // empty')
if [[ "$cmd" == *"git commit"* ]]; then
  dir="${CLAUDE_PROJECT_DIR:-$PWD}"
  cd "$dir" || exit 0
  tests="${COMMIT_GATE_CMD:-}"
  if [ -z "$tests" ]; then
    [ -f package.json ] || { echo 'commit-gate: no COMMIT_GATE_CMD and no package.json, the gate is off' >&2; exit 1; }
    tests='npm test'
  fi
  if ! bash -c "$tests" >/dev/null 2>&1; then
    echo 'BLOCKED: tests are red' >&2
    if [ -n "${COMMIT_GATE_LOG:-}" ]; then echo 'claude-hook blocked' >> "$COMMIT_GATE_LOG"; fi
    exit 2
  fi
fi
exit 0
