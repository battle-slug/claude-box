---
date: 2026-06-08
topic: sandboxed-claude-docker
---

# Sandboxed "Unrestricted" Claude Code in Docker

## Problem Frame

The user wants to run Claude Code fully autonomously — `--dangerously-skip-permissions`, full functionality including subagent spawning — without exposing their Mac. The solution is a Docker sandbox that grants Claude freedom *inside* a hard capability boundary enforced at three layers: **container** (no host files, no escape), **network** (egress allowlist), and **credentials** (one repo-scoped GitHub token). Claude works a single GitHub repo, uses that repo's **Issues** as both its planning surface and its work queue, and persists work by pushing branches — never by writing to the host filesystem.

The agent runs in **prompt-selected modes**: a *planning/debugging* mode where it decomposes a goal (or investigates a bug) into GitHub issues, and an *autonomous execution* mode where it works the issue queue to completion, opening one PR per issue for human review while self-stacking on an integration branch. The sandbox protects the host; a human merge gate on `main` protects the repo.

This brainstorm is inherently technical, so high-level technical direction is captured here as part of the product/architecture decision. Detailed implementation (exact scripts, domain lists, Dockerfile) is left to `/ce:plan`.

## Requirements

- **R1. Unrestricted in-container operation.** Claude runs with `--dangerously-skip-permissions` and full functionality, including spawning subagents (Task tool), entirely inside the container.
- **R2. Clone-on-launch repo isolation.** No host repo bind-mount. The container `git clone`s the target repo fresh on each launch over the allowlisted network. The host filesystem is never exposed to repo work. *(Optional Docker-managed git-cache volume may speed large-repo clones without reintroducing host access.)*
- **R3. Work durability via push.** Claude auto-commits and pushes to a dedicated `work/<task>` branch frequently (per step / periodically). If the container crashes or is stopped, pushed work survives on the remote; relaunch re-clones and checks out that branch to resume. No reliance on local persistence for repo work.
- **R4. Persistent, isolated Claude config.** `~/.claude` (auth, history, plugins) persists in its **own Docker-managed named volume** — not a bind-mount of the host `~/.claude` — so config survives restarts without exposing the user's real home config. The volume is seeded with a declarative plugin manifest (see R10) rather than copied from the host.
- **R5. Network egress allowlist.** Default-deny outbound. Allow only Anthropic API, GitHub (API + git + codeload), and the package registries the target repo needs, via `iptables` + `ipset`.
- **R6. Scoped GitHub credential, injected at runtime.** A fine-grained PAT scoped to the **single target repo** with **Issues + Contents + Pull-requests read-write** and a short expiry. Injected as an env var / secret at `docker run` — never baked into the image. Token step designed so it can later be swapped for App-minted ephemeral tokens.
- **R7. Prompt-selected operating modes.** The user's prompt at attach time selects the mode:
  - **Planning / debugging mode** — Claude decomposes a goal (or investigates a reported bug) into discrete, well-scoped GitHub issues, created with the `agent:draft` label, then stops for human triage. It does not start implementing in this mode.
  - **Autonomous execution mode** — Claude works the `agent:ready` queue to completion (see R11). The two can be chained in one prompt ("plan X, then build it") or run separately.
- **R11. Autonomous backlog loop.** In execution mode Claude repeats, until no `agent:ready` issues remain: select the highest-priority open `agent:ready` issue → branch off `agent/integration` as `work/<issue>` → implement (spawning subagents as needed) → run the repo's tests until green → comment progress on the issue → open a PR targeting `main` for human review → merge `work/<issue>` into `agent/integration` so dependent issues build on it → close the issue. The loop is **idempotent on relaunch**: it re-lists open `agent:ready` issues and skips any that already have an open PR / branch, so a crash mid-loop resumes cleanly.
- **R12. Queue gating via labels.** Planning-mode issues are created as `agent:draft`; the user promotes them to `agent:ready` to admit them to the loop. The loop only ever touches `agent:ready` issues, ordered by priority label / issue number. Unlabeled issues are never picked up. (Issues RW in R6 already covers create/label/comment/close.)
- **R13. Stuck-issue handling + loop safety.** If an issue can't be completed (tests won't pass, blocked on a dependency, repeated failure past an attempt cap), Claude labels it `agent:blocked`, comments why, and moves to the next issue rather than halting the whole loop. The loop is further bounded by the R8 resource limits and reports a run summary (done / PR'd / blocked) at the end.
- **R8. Capability + resource hardening.** `--cap-drop=ALL` (dropped *after* firewall init, which needs NET_ADMIN), `--security-opt=no-new-privileges`, read-only root filesystem with writable `/workspace` + tmpfs, and pids/cpu/mem limits sized to allow subagent fan-out without exhausting the host. The Docker socket is **never** mounted.
- **R9. One-command launcher.** A `claude-box` script (`up` / `attach` / `down`) wires base image + firewall + token + limits + volumes. Default interaction is `docker exec -it <box> tmux attach` — a persistent detach/reattach session with **no listening network service**.
- **R10. Plugin parity via declarative manifest.** The image ships a `~/.claude` config declaring the marketplaces and enabled plugins matching the chosen plugin set — `swift-lsp` and `superpowers` (from `claude-plugins-official` / `obra/superpowers-marketplace`) and `compound-engineering` (from `EveryInc/compound-engineering-plugin`). Plugins are installed from their **GitHub** marketplaces (already covered by the R5 allowlist) on build/first-launch — no host filesystem copy. Updating the plugin set means editing the manifest and rebuilding.

## Success Criteria

- Claude can run unattended on a GitHub issue and produce a reviewable PR, with **zero host filesystem exposure** beyond the isolated `~/.claude` named volume.
- A runaway or compromised agent **cannot**: reach non-allowlisted network destinations, read/write host files, escape via the Docker socket, or exhaust host CPU/memory/PIDs.
- Killing the container mid-task loses **no pushed work**; relaunch resumes from the `work/<issue>` branch.
- Subagent spawning works within the configured resource limits.
- A **planning prompt** turns a goal into a set of triaged `agent:draft` issues; an **execution prompt** drains the `agent:ready` queue, producing one reviewable PR per issue stacked on `agent/integration`, with `main` reaching no code the user didn't merge.
- The loop runs **unattended to queue-exhaustion**, marks issues it can't finish as `agent:blocked` instead of stalling, and a crash mid-loop resumes without duplicating PRs or re-doing closed issues.
- Bringing up a sandbox for a repo is a single command; attaching is a single command; nothing listens on the network by default.

## Scope Boundaries (Non-Goals)

- **Single-user, local** Docker Desktop on macOS — not a hosted or multi-user service.
- **No off-machine/remote access in v1** — no `sshd`. (Launcher may leave room for an optional `--ssh` flag later.)
- **Issues only** — not GitHub Projects board integration.
- **Fine-grained PAT only in v1** — no GitHub App installation-token minting yet (but the token step is swappable).
- **No kernel-level isolation** (gVisor/Kata) or full VM — relies on the container plus Docker Desktop's LinuxKit VM as the outer boundary.
- **Agent never merges to `main`** — it opens PRs and self-stacks on `agent/integration`; merging to `main` is always the human's action.
- **Human triages the queue** — the agent creates `agent:draft` issues but does not promote them to `agent:ready`; admitting work to the loop is a human action.

## Key Decisions

- **Clone-on-launch over bind-mount** — minimizes host file access to ~zero; makes GitHub the persistence layer; produces reviewable branches. (Resolves ideation #5.)
- **Auto-commit/push to `work/<task>` branch** — crash-safe durability without a local persistence surface.
- **`docker exec` + tmux over sshd** — smallest attack surface; no listening service for a same-machine workflow. (Resolves ideation #4.)
- **GitHub Issues as the task dashboard** — native, repo-scoped, cleanly matched by a fine-grained PAT.
- **Fine-grained PAT, short expiry, runtime-injected** — simplest secure-enough credential; swappable for App tokens later.
- **Spine retained from ideation** — official Claude Code devcontainer base (#1), egress allowlist (#2), scoped credential (#3), capability/resource hardening (#6), one-command launcher (#7).
- **Declarative plugin parity over host copy/mount** — all current plugins are GitHub-sourced and GitHub is already allowlisted, so a manifest-driven reinstall gives reproducibility with zero host coupling. (Resolves the plugin-parity question; see R10.)
- **Full autonomy via prompt-selected modes** — planning mode creates `agent:draft` issues; execution mode drains the `agent:ready` queue. Mode is chosen by the user's prompt, not by separate tooling. (See R7, R11.)
- **PR-per-issue + `agent/integration` stacking, human gate on `main`** — gives true unattended iteration while keeping the user in control of what ships. Tests must pass before a PR is opened. (See R11.)
- **Label-gated queue (`agent:draft` → `agent:ready`)** — a lightweight human gate on what the loop is allowed to work, with priority/number ordering. (See R12.)

## Dependencies / Assumptions

- Docker Desktop on macOS; its LinuxKit VM provides an extra isolation layer "for free."
- Target repo is hosted on GitHub with Issues enabled.
- The user creates and supplies the fine-grained PAT at launch (the token is supplied directly, not minted by host `gh`).
- The repo has (or the agent will create) the `agent:draft` / `agent:ready` / `agent:blocked` labels and an `agent/integration` branch.
- **Assumption (definition of "implemented"):** an issue is done when its work passes the repo's tests and a PR targeting `main` is open — not when merged to `main` (that's the human's call).

## Outstanding Questions

### Resolve Before Planning
- *(none — all product decisions resolved)*

### Deferred to Planning
- [Affects R5, R8][Technical] Firewall init needs `NET_ADMIN`, which conflicts with `cap-drop ALL`. Resolve by running firewall setup as root in the entrypoint, then dropping to the non-root Claude user with no capabilities. Confirm the exact mechanism works under Docker Desktop's LinuxKit networking.
- [Affects R5][Needs research] Concrete allowlist set: Anthropic API endpoints, GitHub (api.github.com, github.com, codeload, objects/LFS), and the specific package registries the target repo uses (npm/pip/etc.).
- [Affects R6][Technical] Safest PAT injection: `docker secret` / `--env-file` vs `-e`, avoiding leakage into shell history or child-process env dumps.
- [Affects R7][Technical/Needs research] Drive the issue→comment→PR→close loop via the `gh` CLI (install in image) vs git + GitHub REST API.
- [Affects R3][Technical] Auto-commit/push cadence and `work/<task>` branch naming convention.
- [Affects R8][Technical] Read-only rootfs tuning: which paths (beyond `/workspace` + tmpfs) tools genuinely need writable; resource-limit values that still allow healthy subagent fan-out.
- [Affects R2][Technical] Git-cache volume design for large-repo clone speed without reintroducing stale state.
- [Affects R10][Technical/Needs research] Whether Claude Code auto-installs enabled plugins from `settings.json` config on launch, or whether the entrypoint must run explicit `claude plugin` / marketplace-add commands; and how to pin plugin versions for reproducibility. Confirm plugin install works headlessly (non-interactive) inside the container.
- [Affects R7, R11][Technical/Needs research] How the autonomous loop is actually driven for unattended runs: a single long-lived Claude session iterating internally (with subagents) vs. an external entrypoint loop that invokes `claude -p` headlessly per issue. Determines crash-resume granularity and how the run is launched without an interactive tmux attach.
- [Affects R11][Technical/Needs research] "Tests pass" detection: run the repo's test suite **inside** the container (requires the repo's toolchain/deps — generic across arbitrary repos is hard) vs. wait on **GitHub Actions CI** status after pushing. Likely needs a per-repo hook/config for the test command.
- [Affects R11][Technical] Idempotent-resume mechanics: how the loop detects an issue already has an open PR or in-progress `work/<issue>` branch to avoid duplicate PRs after a relaunch.
- [Affects R7, R12][Technical] Issue granularity/decomposition guidance for planning mode, and the priority-ordering scheme (priority labels vs. issue number) the loop uses to pick "next".
- [Affects R13][Technical] Per-issue attempt cap and overall loop backstops (max issues/run, wall-clock/budget cap) tuned so autonomy doesn't run away on cost or spin on a bad issue.

## Next Steps
→ `/ce:plan` for structured implementation planning.
