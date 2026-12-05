#!/usr/bin/env bash
#
# plugin-test.sh — Phase 3 gate. Verifies the compound-engineering plugin is seeded into
# the image and LOADS deterministically in a headless session inside the sandbox, with its
# ce-* commands available.
#
# Requires Docker running + a Claude credential in secrets/. Usage: docker/plugin-test.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
BOX="${ROOT}/bin/claude-box"
IMAGE="${CLAUDE_BOX_IMAGE:-claude-box:latest}"
NAME="cbplug"; REPO="octocat/Hello-World"; C="claude-box-${NAME}"

pass() { printf '   \033[1;32mPASS\033[0m %s\n' "$*"; }
fail() { printf '   \033[1;31mFAIL\033[0m %s\n' "$*"; cleanup; exit 1; }
cleanup() { "$BOX" down "$NAME" --purge >/dev/null 2>&1 || true; }
trap cleanup EXIT

if [[ ! -s secrets/oauth_token && ! -s secrets/anthropic_key ]]; then
  echo "SKIP: no Claude credential in secrets/ (needed to start a session)"; exit 0
fi

"$BOX" down "$NAME" --purge >/dev/null 2>&1 || true

echo "==> [1/3] build + seed baked into image"
"$BOX" build >/dev/null
docker run --rm --entrypoint sh "$IMAGE" -c 'jq -e ".plugins[\"compound-engineering@compound-engineering-plugin\"]" /opt/claude-seed/installed_plugins.json >/dev/null' \
  || fail "compound-engineering not in the seed"
pass "compound-engineering seeded"

echo "==> [2/3] up"
"$BOX" up "$REPO" --name "$NAME" >/dev/null
docker ps --format '{{.Names}}' | grep -qx "$C" || fail "container not running"
pass "container running"

echo "==> [3/3] plugin loads in headless session + ce-* commands available"
LOADED="$(docker exec -u agent "$C" zsh -lc 'cd /workspace/Hello-World && claude -p "hi" --output-format stream-json --verbose 2>/dev/null | head -1' \
  | python3 -c 'import sys,json
d=json.loads(sys.stdin.read().strip())
print("compound-engineering" in [p.get("name") for p in d.get("plugins",[])] and not (d.get("plugin_errors") or []))')"
[[ "$LOADED" == "True" ]] || fail "compound-engineering did not load cleanly"
pass "compound-engineering loaded, no plugin_errors"

CE="$(docker exec -u agent "$C" zsh -lc 'cd /workspace/Hello-World && claude -p "List only names of your slash commands starting with ce-, comma-separated, nothing else." 2>/dev/null' | tr -d '\n')"
echo "$CE" | grep -q 'ce-brainstorm' || fail "ce-* commands not available (got: ${CE})"
pass "ce-* commands available (ce-brainstorm, ce-plan, ce-work, …)"

"$BOX" down "$NAME" --purge >/dev/null
trap - EXIT
echo "==> PHASE 3 PLUGIN TEST PASSED"
