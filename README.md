# claude-box

A hardened Docker sandbox for running **Claude Code fully autonomously**
(`--dangerously-skip-permissions`, subagents, plugins) on macOS / Docker Desktop, with a
hard capability boundary at three layers: **container** (no host files, no escape),
**network** (default-deny egress allowlist), and **credentials** (one repo-scoped GitHub
token + a Claude key, injected as Docker secrets).

- Requirements: [`docs/brainstorms/2026-06-08-sandboxed-claude-docker-requirements.md`](docs/brainstorms/2026-06-08-sandboxed-claude-docker-requirements.md)
- Plan: [`docs/plans/2026-06-08-001-feat-sandboxed-autonomous-claude-docker-plan.md`](docs/plans/2026-06-08-001-feat-sandboxed-autonomous-claude-docker-plan.md)

## Status

| Phase | Scope | State |
|-------|-------|-------|
| **1** | Hardened container + egress firewall + auth foundation | **✅ done** (full gate passes incl. `claude -p` via subscription token) |
| **2** | `claude-box` launcher, clone-on-launch, interactive attach | **✅ done** (launch test passes) |
| 3 | Plugin parity (build-time seed) | ⚠️ seed built; headless `-p` activation nondeterministic (upstream bug) — see Known limitations |
| 4 | Agent operating model + planning mode | todo |
| 5 | Autonomous orchestrator loop + per-issue state machine | todo |
| 6 | Hardening, resource tuning, per-repo toolchains | todo |
| 7 | Docs & institutional learnings | todo |

## Known limitations

- **Headless plugin activation is nondeterministic (upstream Claude Code bug).** The three
  declared plugins (`superpowers`, `swift-lsp`, `compound-engineering`) are correctly baked into
  the image at `/opt/claude-seed` (with `superpowers` re-bundled so the seed loader can find
  it). But Claude Code's `claude -p` activates seeded plugins inconsistently — a fresh
  container loads all three or none, varying run to run, and `CLAUDE_CODE_SYNC_PLUGIN_INSTALL=1`
  makes it consistently none. This is independent of the seed (upstream issues
  #23737/#28310/#45323). The seed infrastructure is correct and will work once upstream fixes
  headless activation. Most relevant to the Phase 5 autonomous loop; for interactive use,
  attach and check `system/init` / re-run if plugins are missing.

## Use it (interactive)

Once a Claude credential is in `secrets/` (see `secrets/README.md`):

```bash
bin/claude-box up <owner/repo>        # build if needed, launch, clone the repo fresh
bin/claude-box attach <owner/repo>    # interactive Claude in a tmux session (Ctrl-b d to detach)
bin/claude-box status                 # list sandboxes
bin/claude-box down <owner/repo>      # stop & remove (--purge also drops the home volume)
```

- `<owner/repo>` is cloned over the allowlisted network into `/workspace/<repo>`; the agent
  starts there. Public repos need no token; **private repos / pushing need `secrets/gh_token`**.
- `~/.claude` (history/config) persists in a per-repo named volume; `/workspace` is fresh each launch.
- Detach with `Ctrl-b d` — the session keeps running; re-`attach` anytime.

## Phase 1 — build & verify

```bash
# 1. Provide credentials (see secrets/README.md)
printf '%s' 'sk-ant-...'      > secrets/anthropic_key   # optional for steps 1–3
printf '%s' 'github_pat_...'  > secrets/gh_token        # optional for steps 1–3
chmod 600 secrets/*

# 2. Run the Phase 1 gate (builds the image, boots it, checks the firewall + non-root drop)
docker/smoke-test.sh
```

The gate proves: the image builds; the egress firewall **fails closed** (the container
won't stay up unless `example.com` is blocked and `api.github.com` is reachable); the
session runs as the non-root `agent` user; and—if an Anthropic key is present—
`claude -p` authenticates and responds.

### What Phase 1 contains

- `Dockerfile` — `node:20` base (arm64-native), pinned Claude Code `2.1.167`, non-root
  `agent` user with a narrow passwordless-sudo grant for **only** `init-firewall.sh`,
  `iptables-legacy` pinned for Docker Desktop/LinuxKit.
- `docker/init-firewall.sh` — default-deny egress allowlist (GitHub meta CIDRs + Anthropic
  API + npm/PyPI + GitHub CDN/raw/LFS), IPv6 fully blocked, fail-closed verification.
- `docker/entrypoint.sh` — root applies the firewall, wires `/run/secrets/*` into the
  agent, then `gosu`-drops to the non-root user and keeps a tmux server alive to attach to.

> **macOS note:** always run with bridge networking (the launcher does). Never
> `--network=host` — on Docker Desktop, host-net iptables rules apply VM-wide and a bad
> rule can take down Docker's own networking.
