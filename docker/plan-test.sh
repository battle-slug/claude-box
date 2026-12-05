#!/usr/bin/env bash
#
# plan-test.sh — Phase 4 gate. Verifies planning mode: `claude-box plan ... --dry-run`
# decomposes a goal into a structured issue plan (no GitHub writes, so it runs against a
# public repo without a token). Full create-mode needs secrets/gh_token + a writable repo.
#
# Requires Docker running + a Claude credential in secrets/. Usage: docker/plan-test.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; cd "$ROOT"
BOX="${ROOT}/bin/claude-box"
NAME="cbplan"; REPO="octocat/Hello-World"; C="claude-box-${NAME}"

pass() { printf '   \033[1;32mPASS\033[0m %s\n' "$*"; }
fail() { printf '   \033[1;31mFAIL\033[0m %s\n' "$*"; cleanup; exit 1; }
cleanup() { "$BOX" down "$NAME" --purge >/dev/null 2>&1 || true; }
trap cleanup EXIT

if [[ ! -s secrets/oauth_token && ! -s secrets/anthropic_key ]]; then
  echo "SKIP: no Claude credential in secrets/"; exit 0
fi
"$BOX" down "$NAME" --purge >/dev/null 2>&1 || true

echo "==> [1/3] build + up"
"$BOX" build >/dev/null
"$BOX" up "$REPO" --name "$NAME" >/dev/null
docker ps --format '{{.Names}}' | grep -qx "$C" || fail "container not running"
pass "sandbox up"

echo "==> [2/3] plan --dry-run (decompose a goal into a proposed issue plan)"
OUT="$("$BOX" plan "$NAME" "Add a CONTRIBUTING.md contributor guide and a GitHub Actions CI workflow that runs on pull requests" --dry-run 2>&1)"
echo "${OUT}" | tail -30 | sed 's/^/   | /'

echo "==> [3/3] assert a structured issue plan was produced"
echo "${OUT}" | grep -qiE 'acceptance' || fail "no acceptance criteria in proposed plan"
echo "${OUT}" | grep -qiE 'contribut|ci|workflow|action' || fail "plan does not reference the goal"
# nothing should have been created on GitHub (dry-run); we can't write to octocat anyway.
pass "dry-run produced a structured, goal-grounded issue plan"

"$BOX" down "$NAME" --purge >/dev/null
trap - EXIT
echo "==> PHASE 4 PLAN TEST PASSED"
