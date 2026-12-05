#!/usr/bin/env bash
#
# seed-plugins.sh — BUILD-TIME plugin seed -> /opt/claude-seed, loaded at runtime via
# CLAUDE_CODE_PLUGIN_SEED_DIR. Seeds the one plugin we need:
#   compound-engineering@compound-engineering-plugin  (EveryInc/compound-engineering-plugin)
#
# compound-engineering is a *bundled* plugin (source: ./plugins/compound-engineering inside
# its marketplace), which is exactly what the SEED_DIR loader handles — no re-bundling hack.
#
# Runs during `docker build` (full network, no firewall, as root). Needs no Anthropic auth.
set -euo pipefail

export PATH="/usr/local/share/npm-global/bin:${PATH}"
export CLAUDE_CONFIG_DIR=/tmp/claude-build-config
export CLAUDE_CODE_PLUGIN_CACHE_DIR=/opt/claude-seed
# Adding the marketplace is a full git clone (about 50 MB). Claude Code gives up after 120 s
# by default, which a slow connection can exceed; allow 10 minutes.
export CLAUDE_CODE_PLUGIN_GIT_TIMEOUT_MS=600000
mkdir -p /opt/claude-seed

claude plugin marketplace add EveryInc/compound-engineering-plugin
claude plugin install compound-engineering@compound-engineering-plugin

chmod -R a+rX /opt/claude-seed
rm -rf /tmp/claude-build-config

echo "[seed] seeded plugins:"
if command -v jq >/dev/null 2>&1; then
  jq -r '.plugins | keys[]' /opt/claude-seed/installed_plugins.json 2>/dev/null | sed 's/^/  - /'
fi
