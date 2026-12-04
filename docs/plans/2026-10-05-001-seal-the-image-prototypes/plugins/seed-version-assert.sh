#!/bin/bash
# Build-time: pin and inspect the seeded plugin (trust-base content). ARG CE_PLUGIN_VERSION may be empty on first build.
set -euo pipefail
SEED=/opt/claude-seed; ID=compound-engineering@compound-engineering-plugin
rec=$(/usr/bin/jq -c --arg id "$ID" '.plugins[$id][0] | {version, gitCommitSha, installPath}' "$SEED/installed_plugins.json")
echo "[seed] $ID $rec"
ver=$(/usr/bin/jq -r '.version' <<<"$rec"); dir=$(/usr/bin/jq -r '.installPath' <<<"$rec")
if [ -n "${CE_PLUGIN_VERSION:-}" ] && [ "$ver" != "$CE_PLUGIN_VERSION" ]; then
  echo "[seed] seeded version $ver != CE_PLUGIN_VERSION=$CE_PLUGIN_VERSION (bump the ARG deliberately)" >&2; exit 1
fi
# content the managed trust would execute: hooks run under allowManagedHooksOnly because the plugin is force-enabled
if [ -e "$dir/hooks" ] || [ -e "$dir/hooks.json" ] || /usr/bin/jq -e '.hooks' "$dir/.claude-plugin/plugin.json" >/dev/null 2>&1; then
  echo "[seed] plugin $ver ships hooks — review before trusting (allowManagedHooksOnly runs force-enabled plugin hooks)" >&2; exit 1
fi
echo "[seed] mcpServers: $(/usr/bin/jq -c '.mcpServers // {} | keys' "$dir/.claude-plugin/plugin.json") $( [ -f "$dir/.mcp.json" ] && /usr/bin/jq -c '.mcpServers | keys' "$dir/.mcp.json")"
