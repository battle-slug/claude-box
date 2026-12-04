#!/bin/bash
set -euo pipefail
ENVFILE="${1:-/tmp/envfile}"
# R15: lifecycle scripts off unless the launcher opted in (`up --allow-install-scripts`).
ign=true; en=false
if [[ "${CLAUDE_BOX_ALLOW_INSTALL_SCRIPTS:-0}" == 1 ]]; then ign=false; en=true; fi
{
  printf 'export NPM_CONFIG_IGNORE_SCRIPTS=%q\n'  "$ign"   # npm 7-10, pnpm <= 10
  printf 'export PNPM_CONFIG_IGNORE_SCRIPTS=%q\n' "$ign"   # pnpm >= 11 (no longer reads npm_config_*)
  printf 'export YARN_IGNORE_SCRIPTS=%q\n'        "$ign"   # Yarn 1 (bundled in node:20)
  printf 'export YARN_ENABLE_SCRIPTS=%q\n'        "$en"    # Yarn Berry
} >> "$ENVFILE"
