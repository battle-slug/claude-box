#!/usr/bin/env bash
#
# smoke-test.sh — Phase 1 gate. Builds the image and verifies the foundation:
#   1. image builds
#   2. firewall self-verifies (example.com blocked / api.github.com reachable) → fail-closed
#   3. process drops to the non-root 'agent' user
#   4. (optional) `claude -p "hello"` works when secrets/anthropic_key is present
#
# Requires Docker running. No real secrets needed for steps 1–3.
# Usage: docker/smoke-test.sh
set -euo pipefail

IMAGE="claude-box:phase1"
CONTAINER="claude-box-smoke"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT}"

cleanup() { docker rm -f "${CONTAINER}" >/dev/null 2>&1 || true; }
trap cleanup EXIT

echo "==> [1/4] building ${IMAGE}"
docker build -t "${IMAGE}" .

echo "==> [2/4] booting container (firewall must self-verify or the container won't stay up)"
SECRET_ARGS=()
[[ -r secrets/oauth_token ]]   && SECRET_ARGS+=(-v "${ROOT}/secrets/oauth_token:/run/secrets/oauth_token:ro")
[[ -r secrets/anthropic_key ]] && SECRET_ARGS+=(-v "${ROOT}/secrets/anthropic_key:/run/secrets/anthropic_key:ro")
[[ -r secrets/gh_token ]]      && SECRET_ARGS+=(-v "${ROOT}/secrets/gh_token:/run/secrets/gh_token:ro")

# Canonical cap set: root stage needs NET_ADMIN/NET_RAW (firewall), SETUID/SETGID (gosu
# drop), DAC_OVERRIDE (read mounted secrets). The agent ends with zero caps + no-new-privs.
docker run -d --name "${CONTAINER}" \
  --cap-drop=ALL \
  --cap-add=NET_ADMIN --cap-add=NET_RAW \
  --cap-add=SETUID --cap-add=SETGID --cap-add=DAC_OVERRIDE \
  --security-opt=no-new-privileges \
  ${SECRET_ARGS[@]+"${SECRET_ARGS[@]}"} \
  "${IMAGE}" >/dev/null

# Wait for the entrypoint to apply + verify the firewall.
sleep 6
if ! docker ps --filter "name=${CONTAINER}" --filter status=running | grep -q "${CONTAINER}"; then
  echo "!! container is not running — firewall verification likely failed (fail-closed). Logs:"
  docker logs "${CONTAINER}" || true
  exit 1
fi
echo "   firewall applied; container is up. Entrypoint log:"
docker logs "${CONTAINER}" 2>&1 | sed 's/^/   | /'

echo "==> [3/4] confirming egress allowlist + non-root drop"
echo -n "   example.com (expect BLOCKED): "
if docker exec "${CONTAINER}" curl -fsS --max-time 8 https://example.com >/dev/null 2>&1; then
  echo "REACHABLE — FAIL"; exit 1
else echo "blocked OK"; fi

echo -n "   api.github.com (expect ALLOWED): "
if docker exec "${CONTAINER}" curl -fsS --max-time 8 https://api.github.com/zen >/dev/null 2>&1; then
  echo "reachable OK"; else echo "BLOCKED — FAIL"; exit 1; fi

echo -n "   tmux 'box' shell runs as user: "
RUNUSER="$(docker exec "${CONTAINER}" sh -c 'ps -o user= -p "$(pgrep -u agent -n . | head -1)" 2>/dev/null | head -1')"
echo "${RUNUSER:-unknown}"
[[ "${RUNUSER}" == "agent" ]] || { echo "   !! expected agent-owned processes — FAIL"; exit 1; }

echo "==> [4/4] claude headless check (exec AS agent — image USER is root for the entrypoint)"
if [[ -s secrets/oauth_token || -s secrets/anthropic_key ]]; then
  echo "   running: claude -p 'reply with the single word: pong'"
  docker exec -u agent "${CONTAINER}" zsh -lc 'claude -p "reply with the single word: pong" --output-format text' \
    || { echo "   !! claude -p failed (check credential / model access / allowlist)"; exit 1; }
else
  echo "   SKIPPED — no Claude credential (secrets/oauth_token or secrets/anthropic_key); see secrets/README.md"
fi

echo "==> PHASE 1 SMOKE TEST PASSED"
