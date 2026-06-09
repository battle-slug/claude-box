#!/usr/bin/env bash
#
# cb-ensure-labels — idempotently create the claude-box issue labels in the current repo.
# Run as the agent from inside a cloned repo dir (gh infers the repo from the git remote).
# Needs gh authenticated (a GitHub token with Issues: write). Plan: Component 8 bootstrap.
set -euo pipefail

gh label create agent:draft      --color ededed --description "claude-box: drafted by planning mode; awaiting human triage" 2>/dev/null || true
gh label create agent:ready      --color 0e8a16 --description "claude-box: admitted to the autonomous queue"                 2>/dev/null || true
gh label create agent:claimed    --color fbca04 --description "claude-box: being implemented by the loop"                    2>/dev/null || true
gh label create agent:pr-open    --color 1d76db --description "claude-box: PR opened, awaiting human merge"                  2>/dev/null || true
gh label create agent:integrated --color 5319e7 --description "claude-box: merged into agent/integration; issue closed"     2>/dev/null || true
gh label create agent:blocked    --color b60205 --description "claude-box: agent could not complete; needs a human"          2>/dev/null || true
echo "[claude-box] labels ensured: agent:draft/ready/claimed/pr-open/integrated/blocked"
