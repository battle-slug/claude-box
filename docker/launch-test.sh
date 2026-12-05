#!/usr/bin/env bash
#
# launch-test.sh — Phase 2 gate. Exercises the claude-box launcher end-to-end against a
# tiny PUBLIC repo (no GitHub token required):
#   1. build + `up` (clone-on-launch)
#   2. repo cloned fresh into /workspace
#   3. runs as non-root `agent`
#   4. rootfs is read-only, but /workspace is writable
#   5. (optional) `claude -p` works from inside the cloned repo
#   6. `down` removes the container + its workspace volume
#
# Requires Docker running. Usage: docker/launch-test.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
BOX="${ROOT}/bin/claude-box"
TEST_REPO="octocat/Hello-World"
NAME="cbtest"
CONTAINER="claude-box-${NAME}"

pass() { printf '   \033[1;32mPASS\033[0m %s\n' "$*"; }
fail() { printf '   \033[1;31mFAIL\033[0m %s\n' "$*"; cleanup; exit 1; }
cleanup() { "$BOX" down "$NAME" --purge >/dev/null 2>&1 || true; }
trap cleanup EXIT

echo "==> [1/6] build image"
"$BOX" build >/dev/null
pass "image built"

echo "==> [2/6] up (clone-on-launch: ${TEST_REPO})"
"$BOX" up "$TEST_REPO" --name "$NAME"
docker ps --format '{{.Names}}' | grep -qx "$CONTAINER" || fail "container not running"
pass "container running"

echo "==> [3/6] repo cloned into /workspace"
docker exec -u agent "$CONTAINER" test -d /workspace/Hello-World/.git || fail "repo not cloned"
pass "/workspace/Hello-World/.git present"

echo "==> [4/6] runs as non-root agent"
who="$(docker exec -u agent "$CONTAINER" id -un)"
[[ "$who" == "agent" ]] || fail "expected agent, got '$who'"
pass "agent user confirmed"

echo "==> [5/6] read-only rootfs, writable /workspace"
if docker exec -u agent "$CONTAINER" sh -c 'touch /should-fail' 2>/dev/null; then
  fail "rootfs is writable (expected read-only)"
fi
pass "rootfs is read-only"
docker exec -u agent "$CONTAINER" sh -c 'touch /workspace/Hello-World/.cbtest && rm /workspace/Hello-World/.cbtest' \
  || fail "/workspace not writable"
pass "/workspace is writable"

echo "==> [6/6] claude headless check (from inside the repo)"
if [[ -s secrets/oauth_token || -s secrets/anthropic_key ]]; then
  out="$(docker exec -u agent "$CONTAINER" zsh -lc 'cd /workspace/Hello-World && claude -p "reply with the single word: pong" --output-format text' 2>&1 || true)"
  echo "$out" | grep -qi pong || fail "claude -p did not return pong: ${out}"
  pass "claude -p works in repo (subscription auth through allowlist)"
else
  echo "   SKIPPED — no Claude credential"
fi

echo "==> down"
"$BOX" down "$NAME" --purge >/dev/null
if docker ps -a --format '{{.Names}}' | grep -qx "$CONTAINER"; then
  fail "container not removed"
fi
pass "container removed"
trap - EXIT

echo "==> PHASE 2 LAUNCH TEST PASSED"
