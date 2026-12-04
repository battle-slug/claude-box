#!/bin/bash
set -euo pipefail
CLAUDE="${CLAUDE_BIN:-/usr/local/share/npm-global/bin/claude}"
n="$1"; PROMPT="$2"; CTX="$3"; MAX_TURNS="${4:-60}"
[[ -s "$CTX" ]] || { echo "context file missing/empty: $CTX" >&2; exit 70; }
sid="$(</proc/sys/kernel/random/uuid)" 2>/dev/null || sid="$(uuidgen | tr A-F a-f)"
out="/tmp/cb-issue-$n.jsonl"; err="/tmp/cb-issue-$n.err"; res="/tmp/cb-issue-$n.result.json"
rc=0
CLAUDE_BOX_HEADLESS=1 CLAUDE_CODE_SYNC_PLUGIN_INSTALL=1 \
"$CLAUDE" -p "$PROMPT" \
  --output-format stream-json --verbose \
  --session-id "$sid" \
  --setting-sources user --strict-mcp-config \
  --append-system-prompt-file "$CTX" \
  --dangerously-skip-permissions --max-turns "$MAX_TURNS" \
  ${CLAUDE_BOX_MODEL:+--model "$CLAUDE_BOX_MODEL"} ${MAX_BUDGET_USD:+--max-budget-usd "$MAX_BUDGET_USD"} \
  < /dev/null 2>"$err" \
  | /usr/bin/tee "$out" | /usr/bin/jq -c 'select(.type=="result")' > "$res" || rc=$?
# rc is the pipeline status (pipefail): claude's own non-zero exit on is_error/max-turns lands here; decide from $res, not rc
if ! [[ -s "$res" ]]; then echo "claude exited $rc with no result event (see $err)"; exit 1; fi
/usr/bin/jq -r '"subtype=\(.subtype) is_error=\(.is_error) terminal_reason=\(.terminal_reason // "-") turns=\(.num_turns) cost=\(.total_cost_usd) denials=\(.permission_denials|length)"' "$res"
echo "pipeline rc=$rc"
