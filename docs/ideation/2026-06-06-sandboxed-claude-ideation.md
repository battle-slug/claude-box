---
date: 2026-06-06
topic: sandboxed-claude-docker
focus: run unrestricted Claude Code in a Docker sandbox with scoped GitHub creds, persistent repo volume, and remote CLI access
---

# Ideation: Sandboxed "Unrestricted" Claude Code in Docker

## Codebase Context

Greenfield systems-design ideation (no existing codebase to mine). Grounded in the target environment:

- **Platform:** macOS (darwin), Docker Desktop 27.3.1. Docker Desktop runs containers inside a LinuxKit VM, which is itself an isolation boundary you get "for free."
- **Claude Code:** 2.1.167 installed on the host.
- **`gh` CLI:** not assumed on the host — relevant since GitHub task-dashboard creds need to live inside the container.
- **No existing sandbox setup**.
- **Project home:** all artifacts for this effort live in this repository.

**Core reframe:** "unrestricted mode" really means *bypass in-container permission prompts* (`--dangerously-skip-permissions`) while enforcing a **hard capability boundary** at the container + network + credential layers. The real blast radius of an unrestricted agent is exfiltration / supply-chain reach / pushing to the wrong repo — not which local files it can touch. So safety lives in egress filtering and credential scoping more than in filesystem isolation.

## Ranked Ideas

### 1. Start from Anthropic's official Claude Code devcontainer — don't roll your own
**Description:** The `claude-code` repo ships a `.devcontainer` with a non-root user, persistent volumes for `~/.claude` and shell history, and an egress-firewall init script. Fork that as the base instead of writing a Dockerfile from scratch.
**Rationale:** Already solves non-root, persistence, and egress control — the three hardest parts. Highest leverage, lowest effort.
**Downsides:** Inherit its opinions; must read the firewall script to trust it.
**Confidence:** 90% · **Complexity:** Low · **Status:** Explored

### 2. Make network egress the real boundary, not the filesystem
**Description:** Default-deny outbound; allowlist only Anthropic API, GitHub, and package registries (npm/pip) via `iptables` + `ipset`. Mirrors the official `init-firewall.sh`.
**Rationale:** Contains exfiltration and supply-chain reach — the actual risk of an unrestricted agent. Filesystem isolation alone is false comfort.
**Downsides:** Allowlist maintenance when a tool needs a new domain; "why can't it reach X" debugging.
**Confidence:** 88% · **Complexity:** Medium · **Status:** Explored

### 3. Mint a short-lived, repo-scoped GitHub credential at launch
**Description:** No broad PAT. Use a fine-grained PAT scoped to the single repo + its Project board (the "task dashboard"), or a GitHub App installation token that auto-expires. Inject at `docker run` via env/secret — never bake into the image.
**Rationale:** Caps GitHub reach to exactly the one dashboard/repo even if fully compromised.
**Downsides:** GitHub App setup has a learning curve; fine-grained PATs still need manual rotation.
**Confidence:** 85% · **Complexity:** Medium · **Status:** Explored

### 4. Reconsider SSH vs `docker exec`/tmux before committing to sshd
**Description:** For same-machine interactive use, `docker exec -it <box> claude` or attaching a persistent `tmux` session gives the full CLI with zero added attack surface. Run `sshd` only if off-machine/mobile/multi-client access is genuinely needed.
**Rationale:** SSH adds a listening service, key management, and an escape surface — pure cost unless remote access is actually required. A deliberate decision, not a default.
**Downsides:** If remote/phone access is wanted later, sshd gets added anyway.
**Confidence:** 80% · **Complexity:** Low · **Status:** Unexplored (decision to resolve in brainstorm)

### 5. Decide isolation posture: bind-mount vs clone-and-push-out
**Description:** Either (a) bind-mount the host repo (work appears live, but Claude can scribble real files), or (b) clone fresh inside the container and push results out via git (max isolation; review everything as commits/PRs). Either way, persist `~/.claude` as a separate named volume so auth/history/plugins survive restarts.
**Rationale:** The core "persistent volume" decision; trades convenience against blast radius directly.
**Downsides:** Clone-and-push = no live host view; bind-mount = trusting the agent with the working tree.
**Confidence:** 82% · **Complexity:** Low · **Status:** Unexplored (decision to resolve in brainstorm)

### 6. Capability + resource hardening as the safety floor
**Description:** `--cap-drop=ALL`, `--security-opt=no-new-privileges`, read-only rootfs with writable `/workspace` + tmpfs, and pids/cpu/mem limits. Never mount the Docker socket. Pid/cpu limits matter specifically because subagent fan-out spawns many processes.
**Rationale:** Cheap flags, large reduction in escape + runaway-resource risk. The no-socket rule alone blocks the most common escape.
**Downsides:** Read-only rootfs occasionally breaks tools that write outside `/workspace`; needs tuning.
**Confidence:** 86% · **Complexity:** Low · **Status:** Explored

### 7. Package it as a one-command launcher + reusable template
**Description:** A `claude-box <repo>` script (or committed `.devcontainer`) wiring base image + firewall + scoped token + limits + persisted config. Compounds into: instant sandboxed Claude per project, plus parallel isolated agents on different repos/branches.
**Rationale:** Turns a one-off setup into reusable infrastructure.
**Downsides:** Upfront packaging effort; another script to maintain.
**Confidence:** 83% · **Complexity:** Medium · **Status:** Explored

## Rejection Summary

| # | Idea | Reason Rejected |
|---|------|-----------------|
| 1 | Custom Dockerfile from scratch | Reinvents what the official devcontainer already solves (#1) |
| 2 | Filesystem isolation alone for safety | Not the real boundary — egress is (#2) |
| 3 | Bake GitHub token into the image | Secret-hygiene violation; superseded by #3 |
| 4 | userns-remap as primary control on macOS | Docker Desktop's LinuxKit VM already adds a layer; finicky, low marginal value |
| 5 | Mount Docker socket so Claude manages containers | Direct escape hatch — defeats the entire purpose |
| 6 | Full VM (Lima/UTM) or gVisor/Kata runtime | Too expensive vs value for single-user local dev; container-in-Desktop-VM suffices (fallback if max isolation ever needed) |
| 7 | Audit/action logging of all Claude+git+network activity | Strong but secondary; folds into #6/#7 rather than standing alone |

## Session Log
- 2026-06-06: Initial ideation — ~24 candidates generated, 7 survived. User selected the integrated build (#1+#2+#3+#6+#7 as spine, #4/#5 as open decisions) → handing off to ce:brainstorm.
