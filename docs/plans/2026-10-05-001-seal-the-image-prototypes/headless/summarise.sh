#!/bin/bash
# summarise_result <jsonl> -> prints "subtype is_error terminal_reason num_turns total_cost_usd denials" and first denial
set -euo pipefail
jsonl="$1"
res="$(/usr/bin/jq -c 'select(.type=="result")' "$jsonl" | tail -n 1)"
[[ -n "$res" ]] || { echo "no result event"; exit 3; }
/usr/bin/jq -r '"subtype=\(.subtype) is_error=\(.is_error) terminal_reason=\(.terminal_reason // "-") num_turns=\(.num_turns) cost_usd=\(.total_cost_usd) denials=\(.permission_denials|length) errors=\((.errors // [])|join("; "))"' <<<"$res"
# first denied command (from the result) + reason (from the system/permission_denied event with the same tool_use_id; stream-json only)
/usr/bin/jq -r --argjson r "$res" '
  select(.type=="system" and .subtype=="permission_denied") as $d
  | ($r.permission_denials[] | select(.tool_use_id==$d.tool_use_id)) as $p
  | "denied: \($p.tool_input.command // $p.tool_name) — \($d.message // $d.decision_reason_type // "no reason")"' "$jsonl" | head -n 1
