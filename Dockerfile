# syntax=docker/dockerfile:1
#
# claude-box base image — Phase 1 foundation
# A hardened sandbox for running Claude Code (--dangerously-skip-permissions)
# behind a default-deny egress firewall, as a non-root user.
#
# Forked from anthropics/claude-code/.devcontainer. arm64-native on Apple Silicon.
# Plan: docs/plans/2026-06-08-001-feat-sandboxed-autonomous-claude-docker-plan.md (Component 1)

# Node 24 LTS (maintenance phase, end of life 2028-04-30) on Debian bookworm, pinned by the
# multi-arch index digest so every build, amd64 or arm64, starts from the same base. To
# bump, take the top-level Digest from: docker buildx imagetools inspect node:24-bookworm
FROM node:24-bookworm@sha256:9a870218441ce75f25e49dff2ab2a8eefd47004b77da810b4b51986adf4cffcc

ARG CLAUDE_CODE_VERSION=2.1.332
# DL3064 ignored: USERNAME is the box's login name, not a credential.
# hadolint ignore=DL3064
ARG USERNAME=agent
ARG TZ=UTC
ENV TZ=$TZ

# --- system packages -------------------------------------------------------
# Two-stage apt: first the GitHub CLI apt source (gh isn't in Debian's repos),
# then the firewall toolchain (iptables/ipset/iproute2/dnsutils), privilege drop
# (gosu), interactive attach (tmux), and the rest.
# DL3008 ignored: pinning every apt version on a dev base image is brittle. What matters
# for reproducibility is pinned in this file instead: the base image by digest (FROM),
# Claude Code by version (CLAUDE_CODE_VERSION), Go by version and sha256 (GO_*).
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
        jq git gh gosu tmux zsh less procps \
 && rm -rf /var/lib/apt/lists/*

# On arm64/Debian the default iptables backend is nft; Anthropic's firewall tooling
# assumes legacy-compatible behavior and nft can fail to initialize tables under
# Docker Desktop's LinuxKit VM. Pin to legacy. (Plan: arm64 / iptables-legacy note.)
RUN update-alternatives --set iptables  /usr/sbin/iptables-legacy \
 && update-alternatives --set ip6tables /usr/sbin/ip6tables-legacy

# --- language toolchains: Go + Rust ------------------------------------------------
# Baked in at build time: at runtime the agent has no system package manager (non-root,
# read-only rootfs). Dependency fetches at runtime go through the firewall allowlist
# (proxy.golang.org/sum.golang.org, static/index.crates.io).
# Build-time C toolchain for cgo / native crates.
# hadolint ignore=DL3008
RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential pkg-config libssl-dev \
 && rm -rf /var/lib/apt/lists/*

# Go: the tarball is checked against the sha256 that https://go.dev/dl/?mode=json lists
# for it before it is unpacked, and a mismatch fails the build. Bump the three together.
ARG GO_VERSION=1.27.4
ARG GO_SHA256_AMD64=7226736c2339719cda28fbf3a54d71aa63bcefe376e98cef00034268dab24840
ARG GO_SHA256_ARM64=3392582988a273a87ab5043ee1b2c9c17a2c3c00580bf9326c47a2e0aaaeac92
RUN arch="$(dpkg --print-architecture)" \
 && case "${arch}" in \
      amd64) go_sha256="${GO_SHA256_AMD64}" ;; \
      arm64) go_sha256="${GO_SHA256_ARM64}" ;; \
      *)     echo "no Go sha256 pinned for ${arch}" >&2; exit 1 ;; \
    esac \
 && curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${arch}.tar.gz" -o /tmp/go.tgz \
 && printf '%s  /tmp/go.tgz\n' "${go_sha256}" >/tmp/go.tgz.sha256 \
 && sha256sum -c /tmp/go.tgz.sha256 \
 && tar -C /usr/local -xzf /tmp/go.tgz \
 && rm /tmp/go.tgz /tmp/go.tgz.sha256 \
 && /usr/local/go/bin/go version

# Rust via rustup into a shared system location (binaries read-only at runtime; the
# writable CARGO_HOME is set to the agent's home in the runtime ENV below).
ENV RUSTUP_HOME=/usr/local/rustup CARGO_HOME=/usr/local/cargo
# hadolint ignore=DL4006
RUN curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs \
      | sh -s -- -y --no-modify-path --profile minimal --default-toolchain stable \
 && chmod -R a+rX /usr/local/rustup /usr/local/cargo \
 && /usr/local/cargo/bin/rustc --version

# --- non-root user (no sudo: the root stage of the entrypoint applies the firewall) ---
RUN useradd --create-home --shell /usr/bin/zsh "${USERNAME}" \
 && mkdir -p "/home/${USERNAME}/.claude" "/home/${USERNAME}/.tmp" /workspace /opt/claude-seed \
 && chown -R "${USERNAME}:${USERNAME}" "/home/${USERNAME}" /workspace

COPY docker/init-firewall.sh /usr/local/bin/init-firewall.sh
COPY docker/entrypoint.sh    /usr/local/bin/entrypoint.sh
RUN chmod 0755 /usr/local/bin/init-firewall.sh /usr/local/bin/entrypoint.sh

# --- Claude Code -------------------------------------------------------------------
# Pinned to a known-good version for reproducibility. Bump CLAUDE_CODE_VERSION (or build
# with `claude-box build --latest`, which resolves the newest from npm) to update — but
# re-run the gates after, since a new release could change plugin/`-p`/OAuth behavior.
ENV NPM_CONFIG_PREFIX=/usr/local/share/npm-global
ENV PATH=/usr/local/share/npm-global/bin:$PATH
RUN npm install -g "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" \
 && npm cache clean --force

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
    AGENT_USER=${USERNAME} \
    GOPATH=/home/${USERNAME}/go \
    GOTOOLCHAIN=local \
    CARGO_HOME=/home/${USERNAME}/.cargo \
    TMPDIR=/home/${USERNAME}/.tmp \
    GOTMPDIR=/home/${USERNAME}/.tmp
# Toolchain bins on PATH. RUSTUP_HOME stays /usr/local/rustup (read-only, set above);
# CARGO_HOME is the agent's writable home so cargo can cache crates under --read-only.
# The agent-writable bins (`go install` / `cargo install` targets on the home volume) go
# LAST so they can never shadow a system binary; the entrypoint's root stage ignores
# this PATH entirely.
ENV PATH=/usr/local/go/bin:/usr/local/cargo/bin:$PATH:/home/${USERNAME}/go/bin:/home/${USERNAME}/.cargo/bin

# Entrypoint runs as root (the launcher grants only NET_ADMIN, NET_RAW, SETUID, SETGID and
# DAC_OVERRIDE on top of --cap-drop=ALL), applies the firewall, then drops to ${USERNAME}
# via gosu. Root as the final USER is intentional and required — the firewall needs
# NET_ADMIN before the drop.
# hadolint ignore=DL3002,DL3066
USER root
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["keepalive"]
