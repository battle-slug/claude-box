# Build/boot assertion (D6): managed enabledPlugins keys == seed plugin ids, and every seed
# marketplace source is literally one of the managed strictKnownMarketplaces entries.
# usage: jq -r -e -n --slurpfile m managed-settings.json \
#          --slurpfile ip /opt/claude-seed/installed_plugins.json \
#          --slurpfile km /opt/claude-seed/known_marketplaces.json -f seed-check.jq
($m[0].enabledPlugins | to_entries | map(select(.value==true) | .key) | sort) as $managed
| ($ip[0].plugins | keys | sort) as $seeded
| ($m[0].strictKnownMarketplaces) as $allow
| ([ $km[0] | to_entries[] | .value.source ] | all(. as $s | ($allow | index($s)) != null)) as $src_ok
| if $managed == $seeded and $src_ok
  then "seed check OK: \($seeded|join(",")) / \($allow|map(.repo)|join(","))"
  else error("seed check FAILED: managed=\($managed) seeded=\($seeded) marketplace_source_allowed=\($src_ok)") end
