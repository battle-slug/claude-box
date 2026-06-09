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
| **3** | Plugin parity (build-time seed) | **✅ done** — `compound-engineering` loads deterministically; `ce-*` commands available |
| **4** | Agent operating model + planning mode | **✅ done** — `claude-box plan` decomposes a goal into `agent:draft` issues |
| **5** | Autonomous orchestrator loop + per-issue state machine | **✅ done** — verified live end-to-end (branch → implement → open PR → stack on integration → close issue) |
| 6 | Hardening, resource tuning, per-repo toolchains | todo |
| 7 | Docs & institutional learnings | todo |

## Plugins

The container ships the **`compound-engineering`** plugin, pre-seeded at build time into
`/opt/claude-seed` and loaded via `CLAUDE_CODE_PLUGIN_SEED_DIR`. It loads deterministically
in both interactive and headless (`claude -p`) sessions, so the `ce-*` commands
(`ce-brainstorm`, `ce-ideate`, `ce-plan`, `ce-work`, …) are available inside the sandbox.

> Note: seeding *multiple* plugins headlessly — especially external-git-source ones like
> `superpowers` — was nondeterministic (an upstream Claude Code quirk). A single *bundled*
> plugin loads reliably, so the build seeds only `compound-engineering`. To add more later,
> see `docker/seed-plugins.sh` and `agent/settings.json`.

## Language toolchains

Baked into the image (the sandboxed agent can't self-install — non-root, read-only rootfs,
locked-down egress): **Node 20 + npm**, **Go 1.23**, **Rust (stable)**, a C toolchain
(`build-essential`), `make`, `git`, `gh`, `python3` (interpreter only — no `pip`). Dependency
fetches go through the firewall allowlist (npm, PyPI, `proxy.golang.org`/`sum.golang.org`,
`crates.io`). So `npm`/`go`/`cargo` can install deps, build, **and run the test suite**
(`go test`, `cargo test`) inside the sandbox — what CE needs to confirm tests pass before
committing. To add another language, add its toolchain to the `Dockerfile` and its registry
to `docker/init-firewall.sh` (`ALLOWED_DOMAINS`).

## Use it (interactive)

Once a Claude credential is in `secrets/` (see `secrets/README.md`):

```bash
bin/claude-box up <owner/repo>        # build if needed, launch, clone the repo fresh
bin/claude-box attach <owner/repo>    # interactive Claude in a tmux session (Ctrl-b d to detach)
bin/claude-box status                 # list sandboxes
bin/claude-box down <owner/repo>      # stop & remove (--purge also drops the home volume)
```

### Planning mode — turn a goal into GitHub issues

```bash
bin/claude-box plan <owner/repo> "<goal>" --dry-run   # preview the proposed issues (no writes)
bin/claude-box plan <owner/repo> "<goal>"             # create them as agent:draft issues
```

Planning mode explores the repo, decomposes the goal into small, well-scoped issues with
acceptance criteria and `Depends-on:` ordering, and (without `--dry-run`) files them as
**`agent:draft`** for you to triage. You promote the ones to build by relabeling them
**`agent:ready`**. Creating issues needs `secrets/gh_token` (a PAT with Issues: write) and a
repo you can write to; `--dry-run` works on any public repo.

### Autonomous mode — work the queue

```bash
bin/claude-box promote <owner/repo> <issue#>          # agent:draft -> agent:ready (your gate)
bin/claude-box run <owner/repo> [--max-issues N] [--test-cmd "CMD"] [--dry-run] [--force-lease]
```

The orchestrator drains the **`agent:ready`** queue. Per issue it: takes a repo lease,
reconciles an `agent/integration` branch off the default branch, branches `work/issue-<N>`,
has Claude implement the issue, runs `--test-cmd` if given (else skips), opens a **PR to the
default branch for you to merge**, stacks the work onto `agent/integration` so dependents
build on it, and closes the issue. Issues it can't finish get **`agent:blocked`** + a comment
and the loop continues. State lives in issue labels (`agent:claimed`/`pr-open`/`integrated`),
so a crashed run resumes idempotently. The agent **never merges to your default branch** —
that stays your decision. Needs `secrets/gh_token` with Issues/Contents/Pull-requests: write.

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
