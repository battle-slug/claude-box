# inputs: $d[0] declared (base ⊕ overlay), $o[0] overlay (or {}), $e[0] existing user file (or {}), $keys preference allowlist
def obj: if type == "object" then . else {} end;
def inkeys($k): . as $x | any($k[]; . == $x);
($d[0] | obj) as $declared
| ($o[0] | obj | keys) as $ovk
| ($e[0] | obj) as $existing
| ($existing | with_entries(select((.key | inkeys($keys)) and ((.key | inkeys($ovk)) | not)))) as $carried
| $declared * $carried
