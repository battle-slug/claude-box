---
title: Sandboxed Autonomous Claude Code in Docker (claude-box)
type: feat
status: active
date: 2026-06-08
origin: docs/brainstorms/2026-06-08-sandboxed-claude-docker-requirements.md
---

# ✨ Sandboxed Autonomous Claude Code in Docker (`claude-box`)

## Overview

Build `claude-box`: a hardened Docker sandbox on macOS/Docker Desktop that runs Claude Code with `--dangerously-skip-permissions` and full functionality (including subagent spawning), while containing blast radius at three layers — **container** (no host files, no escape), **network** (default-deny egress allowlist), and **credentials** (one repo-scoped GitHub token + a Claude key, injected as Docker secrets). The agent works a single GitHub repo, uses **Issues** as both planning surface and work queue, and persists work only by pushing branches. It runs in two prompt-selected modes: **planning/debugging** (decompose a goal/bug into issues) and **autonomous execution** (drain the queue to completion, one reviewable PR per issue, human-gated on `main`).

All decisions carry forward from the origin requirements doc (R1–R13) (see origin: `docs/brainstorms/2026-06-08-sandboxed-claude-docker-requirements.md`). This plan resolves the origin's seven "Deferred to Planning" questions using external research, and resolves the structural loop gaps surfaced by SpecFlow analysis.

**All project artifacts live in this repository.**

## Problem Statement

Running Claude Code unrestricted on a host is unsafe: with permissions bypassed and an autonomous loop creating branches/PRs and reading attacker-controllable issue text, the real risks are **exfiltration, supply-chain reach, wrong-repo writes, and host compromise** — not which local files get touched (see origin: Codebase Context reframe). Filesystem isolation alone is false comfort. The sandbox must let the agent be fully autonomous inside a boundary that makes those failure modes impossible, while remaining a one-command experience and producing reviewable, human-gated output.

## Proposed Solution

A single hardened container image (forked from Anthropic's official Claude Code `.devcontainer`) plus a `claude-box` launcher script and an in-container orchestrator. The container's entrypoint runs the firewall as root, then drops to a non-root user via `gosu`; Claude and the orchestrator run unprivileged behind a default-deny iptables/ipset egress allowlist. Plugins are pre-seeded at build time. The autonomous loop is an **external shell orchestrator** that invokes `claude -p` headless once per issue, driving an explicit **GitHub-persisted per-issue state machine** that makes the loop idempotent and crash-resumable.

## Technical Approach

### Repository layout

```
claude-box/
├── Dockerfile                      # forked from anthropics/claude-code/.devcontainer
├── docker/
│   ├── init-firewall.sh            # egress allowlist (extends Anthropic's)
│   ├── entrypoint.sh               # root: firewall → gosu drop to non-root
│   └── seed-plugins.sh             # build-time plugin pre-seed into /opt/claude-seed
├── bin/
│   └── claude-box                  # launcher: up | attach | run | plan | down | status
├── orchestrator/
│   ├── loop.sh                     # the conductor (per-issue state machine)
│   ├── github.sh                   # gh/git helpers: lease, labels, idempotency checks
│   └── select-issue.sh             # queue ordering + dependency skip
├── agent/
│   ├── CLAUDE.md                   # operating model: planning vs execution modes
│   ├── settings.json               # enabledPlugins + extraKnownMarketplaces (parity)
│   └── prompts/
│       ├── planning.md             # planning/debugging mode system prompt
│       └── execution.md            # per-issue execution system prompt
├── config/
│   └── claude-box.toml.example     # per-repo: test_command, default_branch, caps
├── docs/
│   ├── ideation/   brainstorms/   plans/   solutions/
└── README.md
```

### Architecture (component view)

```
host (macOS / Docker Desktop, bridge network)
└── claude-box container  [--cap-drop=ALL +NET_ADMIN +NET_RAW, no-new-privileges,
    │                       --read-only, tmpfs /tmp /run, pids/mem/cpu limits,
    │                       NO docker.sock, secrets: gh_token + anthropic_key]
    ├── entrypoint (root) ── init-firewall.sh ── gosu ↓ drop to "agent" (unprivileged)
    ├── tmux server (keeps container alive; attach target)
    ├── orchestrator/loop.sh ──► claude -p (headless, per issue) ──► subagents (Task)
    └── /workspace (fresh git clone each run)        ~/.claude (named volume + seed)
                         │                                   │
                  egress allowlist ──────────────────────────┘
                  → api.anthropic.com · GitHub CIDRs · npm/PyPI · githubusercontent
```

### Component 1 — `Dockerfile` (fork of Anthropic's official devcontainer)

- **Base:** `FROM node:20` (use the **arm64-native** image on Apple Silicon to avoid `iptables` "can't initialize table" emulation failures).
- **Packages:** keep Anthropic's set — `iptables ipset iproute2 dnsutils aggregate jq git gh curl zsh sudo` — and add `gosu` (privilege drop), `tmux` (interactive attach), plus the target repo toolchains needed for in-container tests (Phase 6 / per-repo).
- **User:** non-root `agent` (mirrors Anthropic's `node` user) with a **narrow passwordless sudo grant for exactly `init-firewall.sh`** (`/etc/sudoers.d/agent-firewall`).
- **Claude:** `npm i -g @anthropic-ai/claude-code@2.1.167` — **pin the version** (research: `--bare` may become the `-p` default in a future release and would silently break plugin + OAuth flows).
- **Build-time plugin seed:** run `docker/seed-plugins.sh` (Component 5) to populate `/opt/claude-seed`.
- **Env baked in:** `CLAUDE_CONFIG_DIR=/home/agent/.claude`, `CLAUDE_CODE_PLUGIN_SEED_DIR=/opt/claude-seed`, `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` (drops sentry/statsig from the allowlist), `DISABLE_AUTOUPDATER=1`.
- `ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]`.
- If/iptables-legacy needed: `update-alternatives --set iptables /usr/sbin/iptables-legacy`.

### Component 2 — `init-firewall.sh` (egress allowlist) — resolves origin deferred Q "allowlist set" + "NET_ADMIN/cap-drop"

Extend Anthropic's canonical script (keep its **fail-closed startup verification**: assert `example.com` blocked + `api.github.com/zen` reachable, else exit 1). Allowlist:

| Purpose | Entries | Method |
|---|---|---|
| DNS / loopback / host net | udp/53, lo, host `/24` from default route | pre-allow before DROP |
| Anthropic API | `api.anthropic.com` | resolve A records → ipset |
| GitHub (api/web/git) | CIDRs from `api.github.com/meta` (`.api`,`.web`,`.git`) | `aggregate` → `ipset add` |
| GitHub raw/LFS/CDN | `raw.githubusercontent.com`, `objects.githubusercontent.com`, `codeload.github.com` | resolve → ipset (Fastly/Azure-fronted; **CDN churn = top breakage risk**) |
| npm | `registry.npmjs.org` | resolve → ipset |
| PyPI (if Python repo) | `pypi.org`, `files.pythonhosted.org` | resolve → ipset (Fastly) |

- **DROP default policy** on INPUT/FORWARD/OUTPUT; accept ESTABLISHED,RELATED; accept OUTPUT to `allowed-domains` ipset; `REJECT` (icmp-admin-prohibited) so denied calls fail fast (needs `NET_RAW`).
- **CDN robustness (decision):** v1 uses Anthropic's resolve-at-startup + a periodic refresh timer. **Documented upgrade path** if `*.githubusercontent.com` / `files.pythonhosted.org` churn causes flakiness: switch to **dnsmasq `ipset=`** (populate ipset with the exact IP just answered) or a SNI-allowlisting forward proxy. (See Open Questions OQ1.)
- **NET_ADMIN/cap-drop resolution:** the script runs as **root via the narrow sudo grant in the entrypoint**, requiring `--cap-add=NET_ADMIN --cap-add=NET_RAW` on top of `--cap-drop=ALL`. iptables/ipset rules live in the **kernel network namespace**, so after the entrypoint drops to the non-root `agent`, the rules keep filtering even though `agent` has no `NET_ADMIN` to alter them. **Bridge networking only — never `--network=host`** (on Docker Desktop, host-net iptables rules apply VM-wide and a bad DROP takes down Docker networking).

### Component 3 — `entrypoint.sh` (root → firewall → drop)

```bash
#!/usr/bin/env bash
set -euo pipefail              # running as root (only NET_ADMIN,NET_RAW caps)
/usr/local/bin/init-firewall.sh
# read secrets from files into the agent's process only (not broad env)
export GH_TOKEN="$(cat /run/secrets/gh_token)"
export ANTHROPIC_API_KEY="$(cat /run/secrets/anthropic_key)"
gh auth login --with-token <<<"$GH_TOKEN"      # token via stdin, not URL
exec gosu agent:agent tmux new-session -d -s box \; set -g remain-on-exit on \; \
     ... keep-alive   # container stays up for `claude-box attach`
```

`gosu` takes caps from the **target user's** sets (empty), so the agent never inherits `NET_ADMIN`. `no-new-privileges` blocks regaining it.

### Component 4 — `claude-box` launcher — resolves origin R9

Subcommands (one container per repo, named `claude-box-<repo>`):

- `claude-box up <repo>` — create Docker secrets from local token files; `docker run` with the full hardening flag set (below); container clones `<repo>` fresh into `/workspace` (clone-on-launch, R2); mounts the isolated `~/.claude` named volume + optional git-cache volume.
- `claude-box attach <repo>` — `docker exec -it claude-box-<repo> tmux attach` (interactive; **no listening service**, R4/#4). The tmux session already runs as `agent`, so attach is correct. **Any direct `docker exec` that runs Claude/git must pass `-u agent`** — the image's final `USER` is root (needed for the entrypoint firewall), so a plain `docker exec` lands as root with `HOME=/root` and won't see the agent's credentials. (Verified in Phase 1: this is why the first `claude -p` check failed before adding `-u agent`.)
- `claude-box plan <repo> "<goal>"` — start the agent in **planning mode** (Component 7) inside a tmux window.
- `claude-box run <repo>` — start the **autonomous orchestrator** (Component 8) in a tmux window; detachable, resumable.
- `claude-box status <repo>` / `claude-box down <repo>` — show run summary / stop + remove container (volumes persist).

**Hardening flag set (R8):** `--cap-drop=ALL --cap-add=NET_ADMIN --cap-add=NET_RAW --cap-add=SETUID --cap-add=SETGID --cap-add=DAC_OVERRIDE --security-opt=no-new-privileges --read-only --tmpfs /tmp:rw,noexec,nosuid,size=512m --tmpfs /run:rw,noexec,nosuid --pids-limit=512 --memory=6g --memory-swap=6g --cpus=3 --ulimit nofile=4096:4096` · default seccomp · **no `-v /var/run/docker.sock`** · bridge network.

> **Verified in Phase 1 (cap-set correction):** the root entrypoint genuinely needs `SETUID`+`SETGID` (for the `gosu` drop) and `DAC_OVERRIDE` (to read root-mounted secrets); `--cap-drop=ALL` + only `NET_ADMIN`/`NET_RAW` is insufficient — `gosu` and the cred file-writes fail. The **agent** process still ends with zero usable caps (post-`setuid`, no ambient caps) and `no-new-privileges` blocks regaining them, so the hardening goal holds. The entrypoint writes cred files *as the agent* (via a gosu re-exec) so no `CHOWN`/write-`DAC_OVERRIDE` into agent-owned dirs is needed.

### Component 5 — `seed-plugins.sh` (build-time plugin seed) — resolves origin R10 deferred Q "headless plugin install"

> **Scope (revised):** seeds only the **`compound-engineering`** plugin (the one the user needs). A single *bundled* plugin loads deterministically headless; multiple/external-source plugins did not (see OQ7).

Research finding: `enabledPlugins` does **not** reliably auto-install in headless CLI. So pre-seed at build:

```bash
export CLAUDE_CODE_PLUGIN_CACHE_DIR=/opt/claude-seed
claude plugin marketplace add anthropics/claude-plugins-official
claude plugin marketplace add obra/superpowers-marketplace
claude plugin marketplace add EveryInc/compound-engineering-plugin
claude plugin install superpowers@superpowers-marketplace
claude plugin install compound-engineering@compound-engineering-plugin
claude plugin install swift-lsp@claude-plugins-official    # see note
```

Runtime sets `CLAUDE_CODE_PLUGIN_SEED_DIR=/opt/claude-seed` (read-only, no runtime cloning, offline-robust). `agent/settings.json` declares matching `extraKnownMarketplaces` + `enabledPlugins` for plugin parity. Belt-and-suspenders for `-p`: `CLAUDE_CODE_SYNC_PLUGIN_INSTALL=1` (+ timeout) waits for install before turn 1. Verify load via `stream-json` `system/init` `plugin_errors`.

> **`swift-lsp` note (decision OQ2):** it needs the `sourcekit-lsp` binary, absent from `node:20`. Install it for parity but it is **inert without a Swift toolchain layer**. Recommendation: keep it enabled (harmless) and only add the Swift toolchain if working Swift repos.

### Component 6 — Auth (Claude + GitHub) — resolves origin R6 deferred Q "PAT injection"

- **Claude:** default `ANTHROPIC_API_KEY` via Docker **secret file** → exported into the agent process only. In `-p` mode the key is always used, zero prompts (API billing). Alternative for subscription billing: `CLAUDE_CODE_OAUTH_TOKEN` from `claude setup-token` (note: separate monthly Agent-SDK credit pool from 2026-06-15; incompatible with `--bare`, which we don't use).
- **GitHub:** fine-grained PAT, **single repo**, permissions **Issues: RW, Contents: RW, Pull requests: RW, Metadata: R** (auto). Add **Workflows: write only if** pushed branches touch `.github/workflows/`. Short expiry (7–30d). Injected via Docker secret file; `gh auth login --with-token` from stdin; never in a remote URL or broad env. Logging redacts `github_pat_*`/`ghp_*`. **Future upgrade:** GitHub App installation token (~1h auto-expiring) — the token step is a swappable hook (see origin R6).

### Component 7 — Agent operating model (`CLAUDE.md` + mode prompts) — resolves origin R7

- **Planning/debugging mode** (`claude-box plan`): system prompt instructs Claude to decompose the goal (or investigate a bug) into discrete, well-scoped issues, each created with label **`agent:draft`** and an optional `Depends-on: #N` line (H4); then **stop** for human triage. Does not implement.
- **Autonomous execution mode**: driven by the orchestrator (Component 8); each `claude -p` invocation gets the execution system prompt + the single issue's body, and is told to implement on the current `work/issue-<N>` branch, run tests, and report.

### Component 8 — Orchestrator loop (`loop.sh`) — resolves origin R11/R12/R13 + **all SpecFlow structural gaps**

External shell conductor (continuous-claude pattern): per issue, invoke `claude -p --output-format json --dangerously-skip-permissions --max-turns N --max-budget-usd N`. The loop is built around an explicit **GitHub-persisted per-issue state machine** (the single design that collapses SpecFlow C2/C3/C4/C5/H2/H6/M5/M6):

**Per-issue state machine (labels = durable server-side state):**
```
agent:ready ──claim──► agent:claimed ──implement+test──► agent:pr-open
   ▲ (human promotes        │ (removes agent:ready)            │
    agent:draft)            ▼                                  ▼
                       agent:blocked ◄──fail/conflict──  agent:integrated ──► issue closed
```
Deterministic branch: **`work/issue-<N>`** (supersedes the origin's generic `work/<issue>` for idempotency, L1).

**Run skeleton:**
1. **Bootstrap (idempotent, both modes) — C1:** acquire **repo lease** (atomic `git` ref create `refs/heads/agent/lock` carrying run-id + heartbeat; first writer wins; stale-lease takeover after heartbeat timeout) — **C5 mutual exclusion**. `ensure-labels` (create-if-missing, tolerate 422). Resolve **default branch from the API** (not hardcoded `main`) — M4. **Reconcile `agent/integration`** off the default branch: if absent, cut from default-branch tip; if present, merge default branch in (picks up human merges) → on conflict, **halt run with report** (C4/M5).
2. **Select next issue — M3/H4:** highest priority label rank, then ascending issue number; **skip** (don't block) issues whose `Depends-on:` targets aren't closed/integrated yet.
3. **Re-validate just-in-time — H2:** re-fetch issue; if `agent:ready` removed or issue closed → abort gracefully (leave pushed branch, comment, no PR).
4. **Claim:** atomically swap `agent:ready`→`agent:claimed` *before* work (closes duplicate-PR window) — M1 removes it from the selectable set.
5. **Resume-aware work — C3/H6:** branch decision keys on the **furthest completed phase**, not "PR exists":
   - branch+no PR → resume implementation from existing diff;
   - PR open + integration lacks the merge → resume at integration-merge;
   - integrated + issue open → resume at close.
6. **Implement:** `claude -p` on `work/issue-<N>` (cut off `agent/integration`); subagents allowed; auto-commit/push per step (R3).
7. **Test — H1:** run the per-repo `test_command` (Component 9) with a **separate inner wall-clock + iteration cap**; classify **environmental** failure (network-denied/missing toolchain) vs **assertion** failure → environmental ⇒ `agent:blocked` reason `env`, not retried.
8. **PR — M4:** open PR `work/issue-<N>` → default branch; treat "PR already exists" as success.
9. **Integrate — C2:** merge `work/issue-<N>` → `agent/integration`; on conflict, bounded auto-rebase attempt, else `agent:blocked` reason `conflict:integration` (name the conflicting issue), leave PR open, move on.
10. **Close + cleanup:** label `agent:integrated`, close issue, delete `work/issue-<N>` on success (M6).
11. **Stuck handling — R13/M1:** per-issue attempt counter (in a status comment); after cap ⇒ `agent:blocked` + remove `agent:ready`. **Auth errors halt the whole run** (do not mass-mislabel) — H3.
12. **Caps — R13/L4:** `--max-runs` (issues/run), `--max-cost`/`--max-duration` (orchestrator-side clock + `total_cost_usd` from json output), `--error-threshold` consecutive-failure stop.
13. **Summary — L3:** persist run report as an issue comment / `agent:run-report` artifact (survives tmux detachment), plus stdout.

**Termination — M1/M2:** "no issue with `agent:ready` and not `agent:blocked`." Empty queue at start = success no-op, exit 0 (distinct from auth/bootstrap failure non-zero).

### Component 9 — Test detection — resolves origin R11 deferred Q "tests pass"

Per-repo `config/claude-box.toml` (committed to the target repo or supplied at `up`): `test_command`, `default_branch` override, resource caps, priority-label ranks. Run **in-container** (needs the repo toolchain in the image — Phase 6). If the repo has CI and no local command, fall back to gating on **`gh pr checks`** after push. "No test command configured" ⇒ skip-and-flag (configurable to fail).

## Implementation Phases

### Phase 1 — Hardened container + firewall + auth (foundation)
`Dockerfile`, `init-firewall.sh`, `entrypoint.sh`. **Deliverable:** container boots, firewall self-verifies (example.com blocked / GitHub reachable), drops to non-root, `claude -p "hello"` works via `ANTHROPIC_API_KEY` secret. **Gate:** verify on the target Mac architecture that iptables initializes (legacy vs nft).

### Phase 2 — Launcher + clone-on-launch + interactive attach
`claude-box up/attach/down/status`; clone-on-launch into `/workspace`; isolated `~/.claude` + git-cache volumes; `docker exec`+tmux attach. **Deliverable:** `claude-box up && attach` gives an interactive sandboxed Claude on a freshly-cloned repo.

### Phase 3 — Plugin parity
`seed-plugins.sh`, `agent/settings.json`. **Deliverable:** `system/init` shows all three plugins loaded with no `plugin_errors` (swift-lsp inert-but-present documented).

### Phase 4 — Agent operating model + planning mode
`agent/CLAUDE.md`, mode prompts, label bootstrap. **Deliverable:** `claude-box plan "<goal>"` produces well-scoped `agent:draft` issues with `Depends-on` lines; stops for triage.

### Phase 5 — Autonomous orchestrator + per-issue state machine
`orchestrator/*.sh`: lease, state machine, idempotent resume, integration reconciliation, dependency skip, caps, run report. **Deliverable:** `claude-box run` drains a promoted `agent:ready` queue → one PR per issue stacked on `agent/integration`, human-gated on default branch; kill-and-resume mid-loop produces no duplicate PRs / re-done closed issues.

### Phase 6 — Hardening, resource tuning, per-repo toolchains
Read-only rootfs path tuning; pids/mem/cpu sizing for subagent fan-out (M7 soft Task-concurrency cap below the cgroup ceiling); per-repo test toolchains; redaction; secret hygiene audit.

### Phase 7 — Documentation & institutional learnings
`README.md`; write `docs/solutions/` entries for the now-verified gotchas (NET_ADMIN/cap ordering under LinuxKit, headless plugin install, CDN allowlist churn, PAT-injection hygiene, idempotent loop state machine) — this domain is greenfield in the knowledge base.

## Resolved Product Decisions (SpecFlow contradictions raised to product level)

- **H5 — chained "plan then build" vs the human gate.** Default: **chaining respects the gate** — a chained execution phase no-ops on an empty `agent:ready` queue until a human promotes. Provide an explicit opt-in `--auto-admit` flag that lets a planning phase emit `agent:ready` directly **only for issues it created in that run**, with a loud summary of what was auto-admitted. (Resolves the silent-deadlock.)
- **C4/M5 — `agent/integration` divergence from the default branch.** `agent/integration` is an **ephemeral staging branch, reconciled at run start** by merging the default branch in (picking up out-of-order human merges); it is **never** a merge target for `main` and may be reset when fully behind. Conflict at reconciliation halts with a report rather than guessing.

## System-Wide Impact

### Interaction graph
`claude-box run` → `loop.sh` → (lease ref create) → `select-issue.sh` → `claude -p` → Task subagents → `git push` (work branch) → `gh pr create` → `git merge` (integration) → `gh issue close`. Each GitHub mutation is a network call through the egress allowlist; each is preceded by an idempotency/state check.

### Error & failure propagation
- `claude -p` non-zero (max-turns/budget/auth) → orchestrator classifies: **auth ⇒ halt run**; **work ⇒ attempt counter / blocked**. 
- `init-firewall.sh` self-verify fail → container start fails (fail-closed). 
- iptables `REJECT` → denied egress fails fast (not a hang) → surfaces as a clear network error, distinguishable from assertion failures (H1).
- cgroup OOM/PID kill (M7) → opaque crash → recovered by state-machine resume (C3).

### State lifecycle risks
The four shared-state mutations (branch, PR, integration, issue labels) are sequenced by the per-issue state machine with phase markers; partial completion is recoverable because every phase boundary is a durable GitHub label/ref, not in-memory state. Repo lease prevents concurrent corruption. Stale `work/*` branches are GC'd on success and correlated (not merely existence-checked) on resume.

### API surface parity
Interactive mode (`attach`/`plan`) and autonomous mode (`run`) share the same container, firewall, auth, and clone — only the driver differs (human tmux vs `loop.sh`). Both honor the same per-repo config.

### Integration test scenarios
1. Kill container after `gh pr create`, before integration-merge → resume merges into integration, does not duplicate PR (C3).
2. Human removes `agent:ready` mid-implementation → run aborts that issue gracefully, no PR (H2).
3. Two `claude-box run` on same repo → second blocks on lease (C5).
4. Stacked issues touching same file → second's integration-merge conflicts → `agent:blocked conflict:integration`, loop continues (C2).
5. Human merges PR #5 to default branch mid-run → next run start reconciles integration, no phantom conflict on #5 (C4).

## Acceptance Criteria

### Functional
- [ ] Container boots, firewall self-verifies fail-closed, runs Claude as non-root behind the allowlist (R1, R5, R8).
- [ ] Clone-on-launch; zero host repo mount; `~/.claude` isolated named volume (R2, R4).
- [ ] `ANTHROPIC_API_KEY` + fine-grained PAT injected as Docker secrets, not broad env; `github_pat_*` redacted in logs (R6).
- [ ] The `compound-engineering` plugin loads deterministically (no `plugin_errors`) via build seed; `ce-*` commands available (R10). *(Scoped to the one plugin the user needs; see OQ7.)*
- [ ] Planning mode emits `agent:draft` issues with `Depends-on`; stops for triage (R7).
- [ ] Execution mode drains `agent:ready` → one PR per issue → stacked on `agent/integration` → default branch human-gated (R11, R12).
- [ ] Stuck issues ⇒ `agent:blocked` + comment, loop continues; auth error halts loudly (R13, H3).
- [ ] Idempotent resume: kill mid-loop ⇒ no duplicate PRs, no re-done closed issues (R11, C3).
- [ ] Repo lease prevents concurrent-run corruption (C5).
- [ ] `claude-box attach` interactive via tmux; no listening network service (#4, R4).

### Non-functional / Quality gates
- [ ] No `--network=host`; no docker socket mount; `--cap-drop=ALL` + only the minimal add-backs (NET_ADMIN, NET_RAW, SETUID, SETGID, DAC_OVERRIDE — root stage only); `no-new-privileges`; read-only rootfs; agent process holds zero usable caps (R8).
- [ ] Subagent fan-out works within pids/mem/cpu caps; soft Task cap below cgroup ceiling (R1, M7).
- [ ] `--max-runs` / `--max-cost` / `--max-duration` enforced orchestrator-side (R13).
- [ ] `docs/solutions/` entries written for verified gotchas (Phase 7).

## Alternatives Considered

- **Long-lived single Claude session looping internally** (vs external orchestrator) — rejected: weaker crash recovery, unbounded context cost, muddy observability, in-memory (lossy) idempotency. External `claude -p`-per-issue wins on all four (research: continuous-claude).
- **Two-container netns split** (firewall sidecar + `--network=container:` agent with zero NET_ADMIN) — stronger isolation (agent literally cannot touch rules), documented as a **hardening upgrade**; single-container gosu-drop chosen for v1 to mirror Anthropic's official devcontainer and keep one-container simplicity.
- **Bind-mount / snapshot host plugins** — rejected in brainstorm for host coupling; declarative seed chosen (see origin Key Decisions).
- **GitHub Projects board** — rejected in brainstorm; Issues chosen for clean PAT scoping (see origin).

## Risks & Mitigation

| Risk | Mitigation |
|---|---|
| CDN-fronted allowlist churn (`*.githubusercontent.com`, `files.pythonhosted.org`, LFS) | Resolve+refresh v1; documented dnsmasq `ipset=` / proxy upgrade (OQ1) |
| iptables init fails on Apple Silicon emulation | arm64-native base; iptables-legacy fallback; Phase 1 gate |
| Prompt injection via issue text (June 2026 Claude Code GH Action disclosures) | Single-repo short-expiry token + default-deny egress + per-run caps = bounded blast radius; never trust agent's own permission system as the boundary |
| `--bare` becoming `-p` default breaks plugins/OAuth | Pin Claude Code 2.1.167; test on exact build |
| Short PAT expires mid-long-run | Pre-flight expiry check; auth error halts run loudly (H3); App-token upgrade path |
| `swift-lsp` LSP errors without Swift toolchain | Documented inert-but-present; optional toolchain layer (OQ2) |

## Dependencies / Prerequisites

- Docker Desktop on macOS (LinuxKit VM = outer boundary); arm64 awareness on Apple Silicon.
- Target repo on GitHub with Issues enabled; fine-grained PAT + Anthropic key created by the user and placed in local secret files.
- `gh` CLI is **not** required on the host — token supplied directly (used inside the container, where `gh` is installed).

## Outstanding Questions

### Resolve Before Implementation
- *(none — all blocking product decisions resolved; H5 and C4/M5 decided above)*

### Deferred to Implementation
- **OQ1** [Needs validation] Whether resolve-at-startup + refresh is sufficient for `*.githubusercontent.com` / `files.pythonhosted.org` / LFS, or whether dnsmasq `ipset=` / SNI proxy is needed from day one. Validate against a real repo's dependency fetches.
- **OQ2** [Decision] Keep `swift-lsp` inert vs add a Swift toolchain layer — depends on whether Swift repos are in scope.
- **OQ3** [Technical] Exact `git ref`-based lease implementation + heartbeat/stale-takeover timeout values (C5).
- **OQ4** [Technical] Integration-branch reconciliation mechanics when human uses **squash** merges (SHA divergence) — prefer merge-commit strategy, or detect-by-PR-metadata.
- **OQ5** [Technical] Per-repo toolchain provisioning for in-container tests vs `gh pr checks` fallback (Component 9) across heterogeneous repos.
- **OQ6** [Validation] Fine-grained PAT can create `work/*` branches + open PRs under the repo's branch-protection rules (M4) — verify end-to-end before going autonomous.
- **OQ7** [RESOLVED — affects R10] **Phase-3 finding:** seeding *multiple* plugins headlessly — especially external-git-source ones like `superpowers` (which required re-bundling into the marketplace `plugins/` dir) — made `claude -p` activation **nondeterministic** (a fresh container loaded all or none). Reducing the seed to the **single bundled plugin the user needs (`compound-engineering`)** makes loading **deterministic** (verified 4/4 fresh containers + 5/5 repeated calls; `ce-*` commands available). `superpowers`/`swift-lsp` dropped. If multiple plugins are needed later, the multi-plugin headless flakiness must be revisited (upstream issues #23737/#28310/#45323).

## Sources & References

### Origin
- **Origin document:** [docs/brainstorms/2026-06-08-sandboxed-claude-docker-requirements.md](../brainstorms/2026-06-08-sandboxed-claude-docker-requirements.md) — carried forward: clone-on-launch + push-to-branch durability; `docker exec`+tmux over sshd; GitHub Issues as task dashboard; fine-grained PAT (Issues/Contents/PR RW); declarative plugin parity; cap-hardening + no docker socket; full autonomy via prompt-selected modes; PR-per-issue + integration stacking with human gate on main; label-gated `agent:draft`→`agent:ready` queue.
- Upstream ideation: [docs/ideation/2026-06-06-sandboxed-claude-ideation.md](../ideation/2026-06-06-sandboxed-claude-ideation.md).

### External (research, June 2026)
- [anthropics/claude-code `.devcontainer` (Dockerfile, devcontainer.json, init-firewall.sh)](https://github.com/anthropics/claude-code/tree/main/.devcontainer)
- [Claude Code headless / programmatic](https://code.claude.com/docs/en/headless) · [CLI reference](https://code.claude.com/docs/en/cli-reference) · [Env vars](https://code.claude.com/docs/en/env-vars) · [Discover/install plugins](https://code.claude.com/docs/en/discover-plugins) · [Authentication](https://code.claude.com/docs/en/authentication)
- [OWASP Docker Security Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/Docker_Security_Cheat_Sheet.html) · [gosu](https://github.com/tianon/gosu) · [docker/for-mac#6297 (host-net iptables)](https://github.com/docker/for-mac/issues/6297)
- [CraftCoders: dnsmasq ipset egress firewall](https://craftcoders.app/building-a-simple-domain-name-based-firewall-for-egress-filtering/) · [GitHub meta IP ranges](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/about-githubs-ip-addresses)
- [GitHub: fine-grained PAT permissions](https://docs.github.com/en/rest/authentication/permissions-required-for-fine-grained-personal-access-tokens) · [AnandChowdhary/continuous-claude](https://github.com/AnandChowdhary/continuous-claude) · [Claude Code GitHub Action injection flaw, June 2026](https://thehackernews.com/2026/06/claude-code-github-action-flaw-let-one.html)

### Related work
- SpecFlow gap analysis (planning): per-issue state machine + lease + integration reconciliation resolve C1–C5, H1–H6, M1–M7, L1–L5.
