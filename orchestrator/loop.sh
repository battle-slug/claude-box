#!/usr/bin/env bash
#
# cb-orchestrator — autonomous backlog loop. Runs AS the agent INSIDE a cloned repo dir in
# the sandbox. Drains the agent:ready queue: for each issue it branches off agent/integration,
# has Claude implement it, runs tests (if configured), opens a PR to the default branch for a
# human to merge, stacks the work onto agent/integration so dependents build on it, and closes
# the issue. Issues it can't finish get agent:blocked + a comment and the loop moves on.
#
# Per-issue state machine (labels = durable, crash-resumable state):
#   agent:ready --claim--> agent:claimed --PR--> agent:pr-open --merge--> agent:integrated --> closed
#                              \------------------ agent:blocked (terminal, needs a human) -----/
#
# Plan: Component 8 / R11-R13, with SpecFlow resolutions (lease C5, integration reconcile
# C4, JIT re-validate H2, idempotent resume C3, blocked handling R13). Needs gh authenticated
# (a token with Issues/Contents/Pull-requests write). bash, runs in the Debian container.
set -euo pipefail

MAX_ISSUES="${CB_MAX_ISSUES:-10}"
MAX_TURNS="${CB_MAX_TURNS:-60}"
MAX_BUDGET_USD="${CB_MAX_BUDGET_USD:-}"
TEST_CMD="${CB_TEST_CMD:-}"
DRY_RUN=0
FORCE_LEASE=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --max-issues) MAX_ISSUES="$2"; shift 2 ;;
    --test-cmd)   TEST_CMD="$2"; shift 2 ;;
    --max-turns)  MAX_TURNS="$2"; shift 2 ;;
    --dry-run)    DRY_RUN=1; shift ;;
    --force-lease) FORCE_LEASE=1; shift ;;
    *) echo "cb-orchestrator: unknown flag: $1" >&2; exit 2 ;;
  esac
done

log()  { printf '\033[1;36m[orchestrator]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[orchestrator] WARN:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[orchestrator] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

INTEGRATION="agent/integration"
LOCK_REF="agent/lock"
WORKED=0; DONE=0; BLOCKED=0

# --- preflight -----------------------------------------------------------------------
command -v gh >/dev/null || die "gh not found"
gh auth status >/dev/null 2>&1 || die "GitHub not authenticated (need a gh_token)"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "not inside a git repo (run from the cloned repo dir)"
REPO="$(gh repo view --json nameWithOwner -q .nameWithOwner)" || die "could not resolve repo"
DEFAULT_BRANCH="$(gh repo view --json defaultBranchRef -q .defaultBranchRef.name)"
[[ -n "$DEFAULT_BRANCH" ]] || die "could not resolve default branch"
git config --global --add safe.directory "$(pwd)" 2>/dev/null || true
log "repo=$REPO default-branch=$DEFAULT_BRANCH max-issues=$MAX_ISSUES dry-run=$DRY_RUN"

auth_ok() { gh auth status >/dev/null 2>&1; }

# --- lease (atomic create-if-not-exists via a remote ref; C5) ------------------------
acquire_lease() {
  git fetch -q origin || true
  if git ls-remote --exit-code --heads origin "$LOCK_REF" >/dev/null 2>&1; then
    if [[ "$FORCE_LEASE" == 1 ]]; then
      warn "taking over existing lease ($LOCK_REF) due to --force-lease"
      git push -q origin --delete "$LOCK_REF" 2>/dev/null || true
    else
      die "another run holds the lease ($LOCK_REF). If it's stale, rerun with --force-lease."
    fi
  fi
  local sha; sha="$(git rev-parse "origin/$DEFAULT_BRANCH")"
  git push -q origin "$sha:refs/heads/$LOCK_REF" 2>/dev/null \
    || die "could not acquire lease (concurrent run won the race)"
  log "lease acquired"
}
release_lease() { git push -q origin --delete "$LOCK_REF" 2>/dev/null || true; }

# --- integration branch reconcile (C4/M5) --------------------------------------------
reconcile_integration() {
  git fetch -q origin || true
  if git ls-remote --exit-code --heads origin "$INTEGRATION" >/dev/null 2>&1; then
    git checkout -q -B "$INTEGRATION" "origin/$INTEGRATION"
    if ! git merge -q --no-edit "origin/$DEFAULT_BRANCH"; then
      git merge --abort 2>/dev/null || true
      die "agent/integration conflicts with $DEFAULT_BRANCH — reconcile manually (C4)."
    fi
  else
    git checkout -q -B "$INTEGRATION" "origin/$DEFAULT_BRANCH"
  fi
  git push -q origin "$INTEGRATION"
  log "integration branch '$INTEGRATION' reconciled with $DEFAULT_BRANCH"
}

# --- queue selection: lowest open agent:ready not-blocked with deps met (M1/H4/M3) ---
deps_met() {
  local body="$1" dep st
  while read -r dep; do
    [[ -z "$dep" ]] && continue
    st="$(gh issue view "$dep" --json state -q .state 2>/dev/null || echo OPEN)"
    [[ "$st" == "CLOSED" ]] || return 1
  done < <(printf '%s\n' "$body" | grep -oiE 'depends-on:[[:space:]]*#[0-9]+' | grep -oE '[0-9]+')
  return 0
}
select_next() {
  local nums n labels body
  nums="$(gh issue list --label agent:ready --state open --json number -q '.[].number' | sort -n)"
  for n in $nums; do
    labels="$(gh issue view "$n" --json labels -q '.labels[].name')"
    printf '%s\n' "$labels" | grep -qx agent:blocked && continue
    body="$(gh issue view "$n" --json body -q .body)"
    if deps_met "$body"; then echo "$n"; return 0; fi
  done
  return 0
}

relabel() { # issue, remove-csv, add
  local n="$1" rem="$2" add="$3" l
  local args=() rl=()
  IFS=',' read -r -a rl <<<"$rem"
  for l in ${rl[@]+"${rl[@]}"}; do [[ -n "$l" ]] && args+=(--remove-label "$l"); done
  [[ -n "$add" ]] && args+=(--add-label "$add")
  gh issue edit "$n" ${args[@]+"${args[@]}"} >/dev/null 2>&1 || true
}

block_issue() {
  local n="$1" reason="$2"
  warn "#$n BLOCKED: $reason"
  relabel "$n" "agent:ready,agent:claimed,agent:pr-open" "agent:blocked"
  gh issue comment "$n" --body "claude-box could not complete this automatically: ${reason}. Labeled \`agent:blocked\` for a human." >/dev/null 2>&1 || true
  git checkout -q "$INTEGRATION" 2>/dev/null || true
  BLOCKED=$((BLOCKED + 1))
}

work_issue() {
  local n="$1" branch title body
  branch="work/issue-${n}"
  title="$(gh issue view "$n" --json title -q .title)"
  body="$(gh issue view "$n" --json body -q .body)"
  log "=== issue #$n: $title ==="

  # JIT re-validate (H2): a human may have closed/unlabeled it since selection
  [[ "$(gh issue view "$n" --json state -q .state)" == "OPEN" ]] || { warn "#$n no longer open — skipping"; return 0; }
  printf '%s\n' "$(gh issue view "$n" --json labels -q '.labels[].name')" | grep -qx agent:ready \
    || { warn "#$n no longer agent:ready — skipping"; return 0; }

  if [[ "$DRY_RUN" == 1 ]]; then
    log "[dry-run] would: claim #$n, branch $branch off $INTEGRATION, implement, test, PR, integrate, close"
    return 0
  fi

  relabel "$n" "agent:ready" "agent:claimed"   # claim (M1)

  # branch off integration; resume existing branch if present (C3/H6)
  git fetch -q origin || true
  if git ls-remote --exit-code --heads origin "$branch" >/dev/null 2>&1; then
    git checkout -q -B "$branch" "origin/$branch"; log "resuming existing branch $branch"
  else
    git checkout -q -B "$branch" "$INTEGRATION"
  fi

  # implement with Claude
  log "implementing #$n with claude (max-turns=$MAX_TURNS)..."
  local cl_args=(-p "Implement this GitHub issue.

Issue #${n}: ${title}

${body}"
    --append-system-prompt-file /opt/claude-box/prompts/execution.md
    --dangerously-skip-permissions --max-turns "$MAX_TURNS")
  [[ -n "$MAX_BUDGET_USD" ]] && cl_args+=(--max-budget-usd "$MAX_BUDGET_USD")
  if ! claude "${cl_args[@]}" >"/tmp/cb-issue-$n.log" 2>&1; then
    block_issue "$n" "claude implementation run failed (see /tmp/cb-issue-$n.log)"; return 0
  fi

  # did it produce commits? (H6 — empty branch => blocked)
  if [[ -z "$(git rev-list "$INTEGRATION..$branch" 2>/dev/null)" ]]; then
    block_issue "$n" "no commits were produced for the issue"; return 0
  fi

  # tests (H1): run only if a command is configured; absence = skip-and-proceed
  if [[ -n "$TEST_CMD" ]]; then
    log "running tests: $TEST_CMD"
    if ! ( eval "$TEST_CMD" ) >"/tmp/cb-test-$n.log" 2>&1; then
      block_issue "$n" "tests failed ($TEST_CMD); see /tmp/cb-test-$n.log"; return 0
    fi
  else
    log "no test command configured — skipping test gate"
  fi

  auth_ok || die "GitHub auth lost mid-run — halting before mutating state (token expired?)"

  # push + open PR to default branch (treat 'already exists' as success — C3)
  git push -q -u origin "$branch" --force-with-lease || git push -q -u origin "$branch"
  local pr_url
  if pr_url="$(gh pr create --base "$DEFAULT_BRANCH" --head "$branch" \
        --title "${title} (#${n})" \
        --body "Resolves #${n}

Implemented autonomously by claude-box. Review before merging to \`${DEFAULT_BRANCH}\`. (Stacked on \`${INTEGRATION}\`.)" 2>&1)"; then
    log "opened PR: $pr_url"
  elif printf '%s' "$pr_url" | grep -qi "already exists"; then
    pr_url="$(gh pr list --head "$branch" --state open --json url -q '.[0].url')"
    log "PR already exists: $pr_url"
  else
    block_issue "$n" "failed to open PR: $pr_url"; return 0
  fi
  relabel "$n" "agent:claimed" "agent:pr-open"

  # integrate: merge work branch into integration so dependents build on it (C2)
  git checkout -q -B "$INTEGRATION" "origin/$INTEGRATION"
  if git merge -q --no-edit "$branch"; then
    git push -q origin "$INTEGRATION"
    relabel "$n" "agent:pr-open" "agent:integrated"
  else
    git merge --abort 2>/dev/null || true
    block_issue "$n" "integration merge conflict with $INTEGRATION — PR left open for manual handling"
    return 0
  fi

  # comment + close. NOTE: do NOT delete the work branch — it is the PR's head, and
  # deleting it would auto-close the PR. It is cleaned up when the human merges the PR to
  # the default branch (e.g. GitHub's "automatically delete head branches").
  gh issue comment "$n" --body "Done by claude-box — PR: ${pr_url} (stacked on \`${INTEGRATION}\`; merge the PR to \`${DEFAULT_BRANCH}\` when ready)." >/dev/null 2>&1 || true
  gh issue close "$n" >/dev/null 2>&1 || true
  git checkout -q "$INTEGRATION"
  log "#$n complete (PR #${pr_url##*/} open for review, integrated, issue closed)"
  DONE=$((DONE + 1))
}

# --- main ----------------------------------------------------------------------------
if [[ "$DRY_RUN" == 0 ]]; then
  acquire_lease
  trap 'release_lease' EXIT
fi
cb-ensure-labels >/dev/null 2>&1 || warn "could not ensure labels"
reconcile_integration

while [[ "$WORKED" -lt "$MAX_ISSUES" ]]; do
  next="$(select_next)"
  if [[ -z "$next" ]]; then
    log "queue empty — no workable agent:ready issues remain"
    break
  fi
  WORKED=$((WORKED + 1))
  work_issue "$next"
done

if [[ "$WORKED" -ge "$MAX_ISSUES" && -n "$(select_next)" ]]; then
  warn "hit --max-issues=$MAX_ISSUES cap; more agent:ready issues remain — rerun to continue"
fi
log "RUN SUMMARY: attempted=$WORKED  done=$DONE  blocked=$BLOCKED"
log "Open PRs are stacked on '$INTEGRATION' and awaiting your review/merge to $DEFAULT_BRANCH."
