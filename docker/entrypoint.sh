#!/usr/bin/env bash
#
# entrypoint.sh — PID 1, runs as ROOT (container granted only NET_ADMIN + NET_RAW on top
# of --cap-drop=ALL). Order of operations:
#   1. apply the egress firewall (needs NET_ADMIN/NET_RAW)
#   2. wire credentials from /run/secrets/* into the unprivileged agent (never echoed)
#   3. drop to the agent via gosu and keep the container alive (tmux server to attach to)
#
# After the drop the agent has no NET_ADMIN and cannot alter the firewall, but the kernel
# netns rules keep filtering. Plan: Component 3.
set -euo pipefail

AGENT_USER="${AGENT_USER:-agent}"
GH_TOKEN_FILE="${GH_TOKEN_FILE:-/run/secrets/gh_token}"
ANTHROPIC_KEY_FILE="${ANTHROPIC_KEY_FILE:-/run/secrets/anthropic_key}"

log() { printf '[entrypoint] %s\n' "$*"; }

AGENT_HOME="$(getent passwd "${AGENT_USER}" | cut -d: -f6)"
[[ -n "${AGENT_HOME}" ]] || { echo "[entrypoint] ERROR: user ${AGENT_USER} not found" >&2; exit 1; }

# --- 1. Firewall (root) -------------------------------------------------------------
if [[ "${CLAUDE_BOX_SKIP_FIREWALL:-0}" == "1" ]]; then
  log "WARNING: CLAUDE_BOX_SKIP_FIREWALL=1 — egress allowlist DISABLED (debug only)"
else
  log "applying egress firewall"
  /usr/local/bin/init-firewall.sh
fi

# --- 2. Credentials -> agent home, mode 0600, never logged ---------------------------
set +x
ENV_FILE="${AGENT_HOME}/.claude-box.env"
: >"${ENV_FILE}"
chmod 600 "${ENV_FILE}"

if [[ -r "${ANTHROPIC_KEY_FILE}" ]]; then
  # %q-quote so a key with shell metacharacters can't break the sourced file.
  printf 'export ANTHROPIC_API_KEY=%q\n' "$(cat "${ANTHROPIC_KEY_FILE}")" >>"${ENV_FILE}"
  log "Anthropic API key loaded into agent env"
else
  log "WARNING: no Anthropic key at ${ANTHROPIC_KEY_FILE} — claude will not authenticate"
fi

# Source the creds in every agent shell (.zshenv is read by login + non-login zsh, so
# `docker exec <c> zsh -lc 'claude ...'` and tmux shells both pick it up).
ZSHENV="${AGENT_HOME}/.zshenv"
if ! grep -q '.claude-box.env' "${ZSHENV}" 2>/dev/null; then
  # Written verbatim — $HOME must expand at shell-startup, not now.
  # shellcheck disable=SC2016
  echo '[ -f "$HOME/.claude-box.env" ] && source "$HOME/.claude-box.env"' >>"${ZSHENV}"
fi
chown "${AGENT_USER}:${AGENT_USER}" "${ENV_FILE}" "${ZSHENV}" 2>/dev/null || true

if [[ -r "${GH_TOKEN_FILE}" ]]; then
  # Authenticate gh as the agent, token via stdin (never in argv/env/remote URL).
  if gosu "${AGENT_USER}" gh auth login --with-token <"${GH_TOKEN_FILE}" 2>/dev/null; then
    gosu "${AGENT_USER}" gh auth setup-git >/dev/null 2>&1 || true
    log "GitHub CLI authenticated for ${AGENT_USER}"
  else
    log "WARNING: gh auth login failed (token invalid or no egress yet?)"
  fi
else
  log "WARNING: no GitHub token at ${GH_TOKEN_FILE} — git/gh will be unauthenticated"
fi

# --- 3. Drop to the agent and keep alive --------------------------------------------
# Load creds into the env we hand to the agent's processes (tmux server inherits this).
# shellcheck disable=SC1090
[[ -r "${ENV_FILE}" ]] && source "${ENV_FILE}"

case "${1:-keepalive}" in
  keepalive)
    log "dropping to ${AGENT_USER}; starting tmux server (session 'box')"
    # Start a detached tmux session owned by the agent; it daemonizes and persists.
    gosu "${AGENT_USER}" tmux new-session -d -s box "exec zsh -l" \
      || log "WARNING: failed to start tmux session 'box'"
    log "ready — attach with: docker exec -it <container> tmux attach -t box"
    # Keep PID 1 alive as the agent. (A real init like tini is a Phase 6 polish item;
    # for now sleep keeps the container up and the tmux daemon reparents to it.)
    exec gosu "${AGENT_USER}" sleep infinity
    ;;
  shell)
    exec gosu "${AGENT_USER}" zsh -l
    ;;
  *)
    # Arbitrary command, run as the agent (e.g. the orchestrator in later phases).
    exec gosu "${AGENT_USER}" "$@"
    ;;
esac
