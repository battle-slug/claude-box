#!/usr/bin/env bash
#
# seed-plugins.sh — BUILD-TIME plugin seed -> /opt/claude-seed, loaded at runtime via
# CLAUDE_CODE_PLUGIN_SEED_DIR. Mirrors the declared plugin set (ground truth
# = the declared plugin manifest):
#   superpowers@claude-plugins-official  ·  swift-lsp@claude-plugins-official
#   compound-engineering@compound-engineering-plugin
#
# SEED_DIR loads "bundled" plugins (source: ./plugins/<name>) but not external-git-source
# ones. swift-lsp & compound-engineering are bundled; superpowers is external (its content
# lands in cache/). So after install we BUNDLE superpowers: copy its content into the
# marketplace's plugins/ dir and rewrite its source to ./plugins/superpowers, so it loads
# headlessly like the others. (Plan: Component 5; resolves the headless-plugin-load OQ.)
#
# Runs during `docker build` (full network, no firewall, as root). Needs no Anthropic auth.
set -euo pipefail

export PATH="/usr/local/share/npm-global/bin:${PATH}"
export CLAUDE_CONFIG_DIR=/tmp/claude-build-config
export CLAUDE_CODE_PLUGIN_CACHE_DIR=/opt/claude-seed
SEED=/opt/claude-seed
mkdir -p "${SEED}"

claude plugin marketplace add anthropics/claude-plugins-official
claude plugin marketplace add EveryInc/compound-engineering-plugin

claude plugin install superpowers@claude-plugins-official
claude plugin install compound-engineering@compound-engineering-plugin
# swift-lsp installs & loads fine; only its LSP features are inert without sourcekit-lsp.
claude plugin install swift-lsp@claude-plugins-official \
  || echo "[seed] WARN: swift-lsp install failed (inert without Swift toolchain)"

# --- bundle superpowers so SEED_DIR loads it (external-source -> bundled) ------------
mp="${SEED}/marketplaces/claude-plugins-official"
mj=""
for cand in "${mp}/.claude-plugin/marketplace.json" "${mp}/marketplace.json"; do
  [[ -f "${cand}" ]] && mj="${cand}" && break
done
sp_ver_dir="$(find "${SEED}/cache/claude-plugins-official/superpowers" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | head -1)"
if [[ -n "${mj}" && -n "${sp_ver_dir}" ]]; then
  mkdir -p "${mp}/plugins/superpowers"
  cp -a "${sp_ver_dir}/." "${mp}/plugins/superpowers/"
  jq '(.plugins |= map(if .name=="superpowers" then .source="./plugins/superpowers" else . end))' \
     "${mj}" >"${mj}.tmp" && mv "${mj}.tmp" "${mj}"
  echo "[seed] bundled superpowers into ${mp}/plugins/superpowers"
else
  echo "[seed] WARN: could not bundle superpowers (mj='${mj}' sp_ver_dir='${sp_ver_dir}')"
fi

chmod -R a+rX "${SEED}"
rm -rf /tmp/claude-build-config

echo "[seed] seeded plugins:"
if command -v jq >/dev/null 2>&1; then
  jq -r '.plugins | keys[]' "${SEED}/installed_plugins.json" 2>/dev/null | sed 's/^/  - /'
fi
