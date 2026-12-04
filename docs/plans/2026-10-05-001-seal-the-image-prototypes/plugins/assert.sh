#!/bin/bash
# cb-assert-plugin-seed: SEED and MANAGED must agree (R5d / D6). Exit 0 = OK, prints a reason otherwise.
set -euo pipefail
SEED=${SEED:-/opt/claude-seed}; MANAGED=${MANAGED:-/etc/claude-code/managed-settings.json}; JQ=${JQ:-/usr/bin/jq}
seed_ids=$("$JQ" -r '.plugins | keys | sort | .[]' "$SEED/installed_plugins.json")
managed_ids=$("$JQ" -r '[.enabledPlugins // {} | to_entries[] | select(.value == true) | .key] | sort | .[]' "$MANAGED")
[ -n "$seed_ids" ] || { echo "seed has no plugin record"; exit 1; }
[ "$seed_ids" = "$managed_ids" ] || { echo "plugin id mismatch: seed=[$seed_ids] managed=[$managed_ids]"; exit 1; }
while IFS= read -r id; do
  mp=${id#*@}
  src=$("$JQ" -ce --arg mp "$mp" '.[$mp].source' "$SEED/known_marketplaces.json") \
    || { echo "seed known_marketplaces.json has no entry for $mp"; exit 1; }
  "$JQ" -e --argjson src "$src" '(.strictKnownMarketplaces // []) | index($src) != null' "$MANAGED" >/dev/null \
    || { echo "managed strictKnownMarketplaces lacks the seed source $src"; exit 1; }
  path=$("$JQ" -r --arg id "$id" '.plugins[$id][0].installPath' "$SEED/installed_plugins.json")
  case "$path" in "$SEED"/cache/*) ;; *) echo "record installPath $path is not under $SEED/cache"; exit 1;; esac
  [ -s "$path/.claude-plugin/plugin.json" ] || { echo "no plugin.json at $path"; exit 1; }
done <<<"$seed_ids"
echo "plugin seed OK: $seed_ids"
