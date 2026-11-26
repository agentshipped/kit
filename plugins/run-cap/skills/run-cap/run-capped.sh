#!/usr/bin/env bash
# usage: run-capped.sh SECONDS MAX_TURNS MAX_USD TASK_FILE
secs=$1; turns=$2; usd=$3; task=$4
mkdir -p out
cap="wrapper ${secs}s ${turns}t ${usd}usd"
start=$(date +%s)
timeout "$secs" claude -p "$(cat "$task")" --max-turns "$turns" --max-budget-usd "$usd" --output-format json > out/last.json
rc=$?
dur=$(( $(date +%s) - start ))
files=$(git status --short | wc -l)
if [ "$rc" -eq 124 ]; then
  jq -nc --arg cap "$cap" --argjson d "$dur" --argjson f "$files" '{cap:$cap,ended:"timeout",exit:124,cost:null,secs:$d,files:$f}' >> out/runs.jsonl
  exit 124
fi
sub=$(jq -r '.subtype // "unknown"' out/last.json 2>/dev/null)
cost=$(jq '.total_cost_usd // null' out/last.json 2>/dev/null)
jq -nc --arg cap "$cap" --arg s "${sub:-unknown}" --argjson c "${cost:-null}" --argjson d "$dur" --argjson f "$files" --argjson rc "$rc" '{cap:$cap,ended:$s,exit:$rc,cost:$c,secs:$d,files:$f}' >> out/runs.jsonl
[ "$sub" = "success" ]
