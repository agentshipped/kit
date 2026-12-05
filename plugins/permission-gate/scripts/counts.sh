#!/usr/bin/env bash
# The counts from the end of the video: calls per tool, the total, decisions, every deny with the rule that fired.
# bash counts.sh [path/to/permission-log.jsonl]   (default: .claude/permission-log.jsonl of the project)
log="${1:-${CLAUDE_PROJECT_DIR:-.}/.claude/permission-log.jsonl}"
echo 'calls per tool'
jq -rs 'group_by(.tool) | map("\(.[0].tool)=\(length)") | join("  ")' "$log"
echo 'total calls, then decisions'
jq -s length "$log"
jq -rs 'group_by(.decision) | map("\(.[0].decision)=\(length)") | join("  ")' "$log"
echo 'every deny'
jq -r 'select(.decision=="deny") | [.tool, .target[:46], .rule] | @tsv' "$log"
