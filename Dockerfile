# syntax=docker/dockerfile:1
#
# claude-box base image — Phase 1 foundation
# A hardened sandbox for running Claude Code (--dangerously-skip-permissions)
# behind a default-deny egress firewall, as a non-root user.
#
# Forked from anthropics/claude-code/.devcontainer. arm64-native on Apple Silicon.
# Plan: docs/plans/2026-06-08-001-feat-sandboxed-autonomous-claude-docker-plan.md (Component 1)

FROM node:20-bookworm

ARG CLAUDE_CODE_VERSION=2.1.167
ARG USERNAME=agent
ARG TZ=UTC
ENV TZ=$TZ

# --- system packages -------------------------------------------------------
# Two-stage apt: first the GitHub CLI apt source (gh isn't in Debian's repos),
# then the firewall toolchain (iptables/ipset/iproute2/dnsutils), privilege drop
# (gosu), interactive attach (tmux), and the rest.
# DL3008 ignored: pinning every apt version on a dev base image is brittle; we pin the
# things that matter for reproducibility (Claude Code, base image digest) elsewhere.
# hadolint ignore=DL3008
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl gnupg2 \
 && install -m 0755 -d /usr/share/keyrings \
 && curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
        -o /usr/share/keyrings/githubcli-archive-keyring.gpg \
 && chmod go+r /usr/share/keyrings/githubcli-archive-keyring.gpg \
 && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
        > /etc/apt/sources.list.d/github-cli.list \
 && apt-get update && apt-get install -y --no-install-recommends \
        iptables ipset iproute2 dnsutils aggregate \
        jq git gh sudo gosu tmux zsh less procps \
 && rm -rf /var/lib/apt/lists/*

# On arm64/Debian the default iptables backend is nft; Anthropic's firewall tooling
# assumes legacy-compatible behavior and nft can fail to initialize tables under
# Docker Desktop's LinuxKit VM. Pin to legacy. (Plan: arm64 / iptables-legacy note.)
RUN update-alternatives --set iptables  /usr/sbin/iptables-legacy \
 && update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy

# --- non-root user with a NARROW passwordless sudo grant for ONLY the firewall ----
RUN useradd --create-home --shell /usr/bin/zsh "${USERNAME}" \
 && mkdir -p "/home/${USERNAME}/.claude" /workspace /opt/claude-seed \
 && chown -R "${USERNAME}:${USERNAME}" "/home/${USERNAME}" /workspace

COPY docker/init-firewall.sh /usr/local/bin/init-firewall.sh
COPY docker/entrypoint.sh    /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/init-firewall.sh /usr/local/bin/entrypoint.sh \
 && echo "${USERNAME} ALL=(root) NOPASSWD: /usr/local/bin/init-firewall.sh" \
        > "/etc/sudoers.d/${USERNAME}-firewall" \
 && chmod 0440 "/etc/sudoers.d/${USERNAME}-firewall"

# --- Claude Code (pinned; do NOT float to latest — --bare may become the -p
#     default in a future release and would silently break plugin/OAuth flows) -----
ENV NPM_CONFIG_PREFIX=/usr/local/share/npm-global
ENV PATH=/usr/local/share/npm-global/bin:$PATH
RUN npm install -g "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}"

# --- plugin parity: build-time seed into /opt/claude-seed (Phase 3) -----------------
# Seeds the compound-engineering plugin; consumed read-only at runtime via
# CLAUDE_CODE_PLUGIN_SEED_DIR. agent/settings.json carries the enabledPlugins manifest.
COPY agent/settings.json /opt/claude-box/settings.json
COPY docker/seed-plugins.sh /usr/local/bin/seed-plugins.sh
RUN chmod 0755 /usr/local/bin/seed-plugins.sh && /usr/local/bin/seed-plugins.sh

# --- agent operating model: mode prompts, operating-model doc, label bootstrap (Phase 4) --
COPY agent/prompts /opt/claude-box/prompts
COPY agent/CLAUDE.md /opt/claude-box/CLAUDE.md
COPY docker/cb-ensure-labels.sh /usr/local/bin/cb-ensure-labels
COPY orchestrator/loop.sh /usr/local/bin/cb-orchestrator
RUN chmod 0755 /usr/local/bin/cb-ensure-labels /usr/local/bin/cb-orchestrator

# --- runtime env: plugin seed + quiet the network behind the allowlist ------------
# The compound-engineering plugin is pre-seeded read-only at /opt/claude-seed and loaded
# via SEED_DIR (a single bundled plugin loads deterministically, incl. headless `-p`).
ENV CLAUDE_CONFIG_DIR=/home/${USERNAME}/.claude \
    CLAUDE_CODE_PLUGIN_SEED_DIR=/opt/claude-seed \
    CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 \
    DISABLE_AUTOUPDATER=1 \
    AGENT_USER=${USERNAME}

# Entrypoint runs as root (the container is granted only NET_ADMIN+NET_RAW on top of
# --cap-drop=ALL), applies the firewall, then drops to ${USERNAME} via gosu. Root as the
# final USER is intentional and required — the firewall needs NET_ADMIN before the drop.
# hadolint ignore=DL3002
USER root
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["keepalive"]
