# inputs: $e[0] existing, $n[0] new, $keys preference allowlist
# output: array of top-level policy keys whose value differs (empty array => no MIGRATED line)
def obj: if type == "object" then . else {} end;
def inkeys($k): . as $x | any($k[]; . == $x);
def strip($k): with_entries(select((.key | inkeys($k)) | not));
($e[0] | obj | strip($keys)) as $a
| ($n[0] | obj | strip($keys)) as $b
| [ (($a + $b) | keys[]) | select($a[.] != $b[.]) ]
