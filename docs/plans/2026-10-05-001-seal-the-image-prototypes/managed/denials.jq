# usage: jq -r -s -f denials.jq cb-issue-N.jsonl
# one line per denial: <tool> <command-or-path> :: <reason text from the tool_result>
(map(select(.type=="result")) | last) as $res
| [ .[] | select(.type=="user") | .message.content[]? | select(.type=="tool_result") ] as $results
| ($res.permission_denials // [])[]
| . as $d
| ($results[] | select(.tool_use_id == $d.tool_use_id) | .content
   | if type=="array" then map(.text? // "") | join(" ") else tostring end) as $reason
| "\($d.tool_name) \($d.tool_input.command // $d.tool_input.file_path // "") :: \($reason)"
