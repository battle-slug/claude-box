#!/bin/bash
#
# entrypoint.sh — two-stage. PID 1 starts as ROOT, applies the firewall and reads the
# mounted secrets, then re-execs itself via gosu as the unprivileged 'agent'. The agent
# stage writes its OWN home files (so root never needs to write into agent-owned dirs)
# and starts the keep-alive tmux server.
#
# Required capabilities for the ROOT stage (on top of --cap-drop=ALL):
#   NET_ADMIN, NET_RAW  -> iptables/ipset firewall
#   SETUID, SETGID      -> gosu privilege drop
#   DAC_OVERRIDE        -> read root/foreign-owned /run/secrets/* across Docker Desktop mounts
# After the gosu drop the agent runs as a normal user with NO capabilities; combined with
# --security-opt=no-new-privileges it cannot regain them.  (Plan: Component 3; resolves
# the NET_ADMIN/cap-ordering deferred question empirically.)
set -euo pipefail

# Root never resolves a command through the image PATH: it ends with agent-writable dirs
# (~/go/bin, ~/.cargo/bin on the persistent home volume), where an earlier session could
# plant a binary named like one this stage runs. The agent's PATH is handed back only
# when gosu execs the agent stage.
if (( EUID == 0 )); then
  AGENT_PATH="${PATH}"
  export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
fi

AGENT_USER="${AGENT_USER:-agent}"
log() { printf '[entrypoint] %s\n' "$*"; }

# ===========================================================================
# STAGE 2 — running as the agent (re-exec'd via gosu; secrets arrive via env)
# ===========================================================================
if [[ "${CLAUDE_BOX_STAGE:-}" == "agent" ]]; then
  umask 077

  # Plugin parity: the plugin content is pre-seeded read-only at /opt/claude-seed and
  # loaded via CLAUDE_CODE_PLUGIN_SEED_DIR. We just ensure ~/.claude/settings.json carries
  # the enabledPlugins manifest (merge over any existing settings).
  mkdir -p "${HOME}/.claude"
  if [[ -f /opt/claude-box/settings.json ]]; then
    if [[ -s "${HOME}/.claude/settings.json" ]] && command -v jq >/dev/null 2>&1 \
       && jq -s '.[0] * .[1]' "${HOME}/.claude/settings.json" /opt/claude-box/settings.json \
            >"${HOME}/.claude/settings.json.tmp" 2>/dev/null; then
      mv "${HOME}/.claude/settings.json.tmp" "${HOME}/.claude/settings.json"
    else
      cp /opt/claude-box/settings.json "${HOME}/.claude/settings.json"
    fi
    log "plugin manifest applied to ~/.claude/settings.json"
  fi

  # Plugin install reconciliation. Claude Code's SEED_DIR loader registers the seeded
  # plugin into ~/.claude but records a HOME installPath it never populates, leaving a
  # dangling install so the plugin silently fails to load (missing skills/commands). The
  # seed ships its own manifest already pointing at the valid read-only seed path, so we
  # merge that into the home config on every start: seeded entries win, any other
  # user-installed plugins/marketplaces are preserved. Idempotent, and also repairs a
  # persisted home volume across plugin version bumps.
  SEED_DIR="${CLAUDE_CODE_PLUGIN_SEED_DIR:-/opt/claude-seed}"
  if [[ -f "${SEED_DIR}/installed_plugins.json" ]]; then
    mkdir -p "${HOME}/.claude/plugins"
    HOME_IP="${HOME}/.claude/plugins/installed_plugins.json"
    if [[ -s "${HOME_IP}" ]] && command -v jq >/dev/null 2>&1 \
       && jq -s '{version: 2, plugins: (.[0].plugins + .[1].plugins)}' \
            "${HOME_IP}" "${SEED_DIR}/installed_plugins.json" >"${HOME_IP}.tmp" 2>/dev/null; then
      mv "${HOME_IP}.tmp" "${HOME_IP}"
    else
      cp "${SEED_DIR}/installed_plugins.json" "${HOME_IP}"
    fi
    if [[ -f "${SEED_DIR}/known_marketplaces.json" ]]; then
      HOME_MP="${HOME}/.claude/plugins/known_marketplaces.json"
      if [[ -s "${HOME_MP}" ]] && command -v jq >/dev/null 2>&1 \
         && jq -s '.[0] * .[1]' "${HOME_MP}" "${SEED_DIR}/known_marketplaces.json" \
              >"${HOME_MP}.tmp" 2>/dev/null; then
        mv "${HOME_MP}.tmp" "${HOME_MP}"
      else
        cp "${SEED_DIR}/known_marketplaces.json" "${HOME_MP}"
      fi
    fi
    log "plugin install reconciled from seed (${SEED_DIR})"
  fi

  ENV_FILE="${HOME}/.claude-box.env"
  : >"${ENV_FILE}"
  # Credential precedence: a subscription OAuth token (claude setup-token) is preferred.
  # If an API key were ALSO present Claude Code would let the API key win, so we omit it
  # when an OAuth token is provided, to keep billing on the subscription. (%q-quote so a
  # value with shell metacharacters can't break the sourced file.)
  if [[ -n "${CLAUDE_CODE_OAUTH_TOKEN:-}" ]]; then
    printf 'export CLAUDE_CODE_OAUTH_TOKEN=%q\n' "${CLAUDE_CODE_OAUTH_TOKEN}" >>"${ENV_FILE}"
    [[ -n "${ANTHROPIC_API_KEY:-}" ]] && \
      log "NOTE: both OAuth token and API key supplied — using the OAuth (subscription) token"
    log "Claude OAuth subscription token written to agent env"
  elif [[ -n "${ANTHROPIC_API_KEY:-}" ]]; then
    printf 'export ANTHROPIC_API_KEY=%q\n' "${ANTHROPIC_API_KEY}" >>"${ENV_FILE}"
    log "Anthropic API key written to agent env"
  else
    log "WARNING: no Claude credential (OAuth token or API key) — claude will not authenticate"
  fi

  # Default model (configurable via CLAUDE_BOX_MODEL at `up`). Applies to interactive
  # sessions, the orchestrator, and subagents; /model can still override per session.
  if [[ -n "${CLAUDE_BOX_MODEL:-}" ]]; then
    printf 'export ANTHROPIC_MODEL=%q\n' "${CLAUDE_BOX_MODEL}" >>"${ENV_FILE}"
    log "default model: ${CLAUDE_BOX_MODEL}"
  fi

  # Source creds/env in every agent shell (.zshenv is read by login + non-login zsh).
  ZSHENV="${HOME}/.zshenv"
  if ! grep -q '.claude-box.env' "${ZSHENV}" 2>/dev/null; then
    # shellcheck disable=SC2016
    printf '%s\n' '[ -f "$HOME/.claude-box.env" ] && source "$HOME/.claude-box.env"' >>"${ZSHENV}"
  fi

  # Interactive convenience: typing `claude` always runs unrestricted. The FLAG (unlike the
  # shift+tab toggle) propagates to subagents, so spawned tasks don't re-prompt. Lives in
  # .zshrc (interactive shells only), so it never affects the orchestrator's `zsh -lc`.
  ZSHRC="${HOME}/.zshrc"
  if ! grep -q 'dangerously-skip-permissions' "${ZSHRC}" 2>/dev/null; then
    printf "%s\n" "alias claude='claude --dangerously-skip-permissions'" >>"${ZSHRC}"
  fi

  if [[ -n "${GH_TOKEN:-}" ]]; then
    # Git credentials straight from the token — robust private clone/push, no network call.
    # (The token is the password; the username is ignored by GitHub.)
    git config --global credential.helper store
    printf 'https://x-access-token:%s@github.com\n' "${GH_TOKEN}" >"${HOME}/.git-credentials"
    chmod 600 "${HOME}/.git-credentials"
    # gh CLI authenticates from the GH_TOKEN env var — no `gh auth login` network validation
    # (which is flaky right after the firewall comes up). Persist it for agent shells.
    printf 'export GH_TOKEN=%q\n' "${GH_TOKEN}" >>"${ENV_FILE}"
    export GH_TOKEN
    log "GitHub configured (git credentials + GH_TOKEN for gh CLI)"
  else
    log "WARNING: no GitHub token — git/gh will be unauthenticated"
  fi

  # Clone-on-launch: fetch the target repo fresh into /workspace (a per-launch volume).
  start_dir="/workspace"
  if [[ -n "${CLAUDE_BOX_REPO:-}" ]]; then
    case "${CLAUDE_BOX_REPO}" in
      *://*|git@*) repo_url="${CLAUDE_BOX_REPO}" ;;
      */*)         repo_url="https://github.com/${CLAUDE_BOX_REPO%.git}.git" ;;
      *)           repo_url="${CLAUDE_BOX_REPO}" ;;
    esac
    repo_name="$(basename "${CLAUDE_BOX_REPO%.git}")"
    dest="/workspace/${repo_name}"
    if [[ -d "${dest}/.git" ]]; then
      log "repo already present at ${dest}"
      start_dir="${dest}"
    else
      log "cloning ${repo_url} -> ${dest}"
      # Retry + verify: a brand-new fine-grained token can be briefly un-propagated, making
      # the first clone return an empty checkout (no HEAD) for a non-empty repo. Re-clone
      # until we actually have commits, or the remote is confirmed empty.
      clone_attempt=0
      while [[ "${clone_attempt}" -lt 5 ]]; do
        clone_attempt=$((clone_attempt + 1))
        rm -rf "${dest}"
        if ! git clone --no-progress "${repo_url}" "${dest}" 2>&1; then
          log "clone attempt ${clone_attempt} failed; retrying in 3s"; sleep 3; continue
        fi
        if git -C "${dest}" rev-parse HEAD >/dev/null 2>&1; then
          start_dir="${dest}"; log "clone complete ($(git -C "${dest}" rev-parse --short HEAD))"; break
        fi
        if [[ -z "$(git -C "${dest}" ls-remote origin 2>/dev/null)" ]]; then
          start_dir="${dest}"; log "remote is empty — starting in a fresh checkout"; break
        fi
        log "clone attempt ${clone_attempt} got an empty checkout despite a non-empty remote; retrying in 3s"
        sleep 3
      done
      [[ "${start_dir}" == "${dest}" ]] || log "WARNING: clone did not succeed — starting in /workspace"
    fi
  fi

  case "${1:-keepalive}" in
    keepalive)
      log "starting tmux server (session 'box') in ${start_dir}"
      tmux new-session -d -s box -c "${start_dir}" "exec zsh -l" \
        || log "WARNING: tmux session start failed"
      log "ready — attach with: docker exec -it <container> tmux attach -t box"
      # Keep PID 1 alive. (A real init like tini is a Phase 6 polish item.)
      exec sleep infinity
      ;;
    shell)
      cd "${start_dir}" 2>/dev/null || true
      exec zsh -l
      ;;
    *)
      cd "${start_dir}" 2>/dev/null || true
      exec "$@"
      ;;
  esac
fi

# ===========================================================================
# STAGE 1 — running as root
# ===========================================================================
GH_TOKEN_FILE="${GH_TOKEN_FILE:-/run/secrets/gh_token}"
ANTHROPIC_KEY_FILE="${ANTHROPIC_KEY_FILE:-/run/secrets/anthropic_key}"
OAUTH_TOKEN_FILE="${OAUTH_TOKEN_FILE:-/run/secrets/oauth_token}"

if [[ "${CLAUDE_BOX_SKIP_FIREWALL:-0}" == "1" ]]; then
  log "WARNING: CLAUDE_BOX_SKIP_FIREWALL=1 — egress allowlist DISABLED (debug only)"
else
  log "applying egress firewall"
  /usr/local/bin/init-firewall.sh
fi

# Read secrets into the environment (never echoed) to hand to the agent stage.
set +x
export CLAUDE_CODE_OAUTH_TOKEN=""
export ANTHROPIC_API_KEY=""
export GH_TOKEN=""
if [[ -r "${OAUTH_TOKEN_FILE}" ]]; then
  CLAUDE_CODE_OAUTH_TOKEN="$(cat "${OAUTH_TOKEN_FILE}")"
fi
if [[ -r "${ANTHROPIC_KEY_FILE}" ]]; then
  ANTHROPIC_API_KEY="$(cat "${ANTHROPIC_KEY_FILE}")"
fi
if [[ -z "${CLAUDE_CODE_OAUTH_TOKEN}" && -z "${ANTHROPIC_API_KEY}" ]]; then
  log "no Claude credential at ${OAUTH_TOKEN_FILE} or ${ANTHROPIC_KEY_FILE}"
fi
if [[ -r "${GH_TOKEN_FILE}" ]]; then
  GH_TOKEN="$(cat "${GH_TOKEN_FILE}")"
else
  log "no GitHub token at ${GH_TOKEN_FILE}"
fi

export CLAUDE_BOX_STAGE="agent"
log "dropping to ${AGENT_USER}"
PATH="${AGENT_PATH:-${PATH}}" exec /usr/sbin/gosu "${AGENT_USER}" "$0" "$@"
