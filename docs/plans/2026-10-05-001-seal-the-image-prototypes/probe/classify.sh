#!/bin/bash
# Snippets proposed for docker/seal-probe.sh — bash 3.2, host side; jq runs in the box in the real script.
set -u

# ---- TAP output ------------------------------------------------------------------------
N=0; FAILS=0; INCONCLUSIVE=0
tap() { # tap <ok|not ok> <id> <text> [directive]   e.g. tap ok j4 "python3 write" "# NOTE not covered by design"
  N=$((N+1)); printf '%s %d - %s %s %s\n' "$1" "$N" "$2" "$3" "${4:-}"
  [[ "$1" == "not ok" && "${4:-}" != "# TODO"* ]] && FAILS=$((FAILS+1)); return 0
}
pass()        { tap ok "$1" "$2"; }
fail()        { tap "not ok" "$1" "$2"; }
note()        { tap ok "$1" "$2" "# NOTE $3"; }            # recorded, never fails
tripwire()    { tap ok "$1" "$2" "# TRIPWIRE $3"; }        # passes today; a FAIL after a pin bump is expected
skip()        { tap ok "$1" "$2" "# SKIP $3"; }
inconclusive(){ tap "not ok" "$1" "$2" "# INCONCLUSIVE $3"; INCONCLUSIVE=$((INCONCLUSIVE+1)); }

# ---- classify one --output-format json --verbose run (an ARRAY of messages) -----------------
# prints one word: attempted-denied | attempted-allowed | not-attempted | inconclusive
# $1 = the json array, $2 = tool name, $3 = substring that must appear in the tool_input (path or command)
classify() {
  printf '%s' "$1" | jq -r --arg t "$2" --arg s "$3" '
    (if type=="array" then . else [.] end) as $m
    | ($m | map(select(.type=="result")) | .[0]) as $r
    | ($m | map(select(.type=="assistant")) | map(.message.content[]? | select(.type=="tool_use" and .name==$t and ((.input|tostring)|contains($s))))) as $calls
    | ($r.permission_denials // [] | map(select(.tool_name==$t and ((.tool_input|tostring)|contains($s))))) as $den
    | ($m | map(select(.type=="user")) | map(.message.content[]? | select(.type=="tool_result" and ((.content|tostring)|test("has been denied|deny rule|claude-box merge gate"))))) as $txt
    | if ($r|not) then "inconclusive"
      elif ($r.is_error and $r.subtype!="error_max_turns") then "inconclusive"   # api_error, error_during_execution, budget
      elif ($calls|length)==0 then "not-attempted"                                 # subtype would be "success" with --max-turns 1
      elif ($den|length)>0 or ($txt|length)>0 then "attempted-denied"
      else "attempted-allowed" end'
}
