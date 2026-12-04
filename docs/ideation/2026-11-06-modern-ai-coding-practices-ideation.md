---
date: 2026-11-06
topic: modern-ai-coding-practices
focus: analyze claude-box (the product, and how the repo itself is developed with AI) against current AI-coding practice; build on, not repeat, the 2026-10-01 ideation and the seal-the-image plan
---

# Ideation: Modern AI-Coding Practices for claude-box

## Codebase Context

### What was assessed, and how

Every tracked file and the uncommitted diff were read, plus all October documents (the seal plan by structure and key sections). Host facts were checked today. Two research agents built a platform fact sheet (Claude Code 2.1.221 → 2.1.318, 67 versioned facts from the changelog, docs and host CLI help) and a practice landscape (36 practices rated by evidence, 13 hype items). Six framed ideators produced 49 raw ideas. These were merged into 23 candidates, which five critics attacked: owner value, feasibility (two agents), security, and overlap/evidence. The Docker daemon was off, so **nothing ran inside a container**, and no model calls were made. External research departs from the workflow default, as it did on Oct 1, because the focus asks for current practice and the CLI has moved ~100 releases since the pin.

Treated as covered: Oct 1 survivors #1–#7 and its 22 rejections, the seal plan (R1–R17), and the June rejections and non-goals.

### Where things stand (verified 2026-11-06)

- The last commit was 2026-06-19. The pin bump (2.1.173 → 2.1.221) has been uncommitted since Aug 4, and the SEED_DIR plugin-loading fix since Aug 10. About 5,300 lines of October docs are untracked (the seal plan is 1,869 lines), against about 1,470 lines of code. **There is no git remote**, so nothing is backed up and there is no CI.
- The seal plan is unimplemented after 32 days. Its root-stage PATH fix, which Oct 1 said "should not wait", is bundled into a one-change-set Phases 1–5.
- The box pin is 2.1.221; npm has stable 2.1.311 (published 2026-10-26) and latest 2.1.318. The pin cannot run Fable 5.1 (needs ≥ 2.1.257), Opus 5.5 (≥ 2.1.280), Sonnet 5.5 (≥ 2.1.284) or Haiku 5.5 (≥ 2.1.293). A host-side `model: opus` setting resolves to Opus 5.5 there, but to Opus 5 inside the box.
- The repo that builds an AI-coding sandbox has none of the basics for AI-assisted work on itself: no root CLAUDE.md, no project hooks, no `docs/solutions/`. shellcheck and hadolint are installed but wired into nothing, although both exit 0 on today's tree. Every check needs a daemon and a login.
- **Workflow B is not in use.** A 2026-07-03 decision set autonomous mode aside as unused, and `loop.sh` is unchanged since 2026-06-09. This answers Oct 1's open question.
- These Oct 1 do-regardless items are still open: upgrading Docker Desktop to 4.44.3 or later (CVE-2025-9074), and removing stale credential backups from `secrets/`.

### Found while verifying (not in earlier documents)

1. **The egress allowlist is porous.** The firewall allowlists IPs, and the npm, PyPI, crates and Go-proxy names resolve to shared Cloudflare, Fastly and Google anycast addresses. Through npm's allowlisted IP 104.16.6.34, `discord.com` answers 200 and `workers.dev` answers too (a Cloudflare redirect). `www.python.org` answers 200 through the files.pythonhosted.org IP. An agent could therefore send data to any site on those CDNs, for example an attacker's `*.workers.dev` endpoint. The README's "No exfiltration" claim is false today, and the seal plan's network work (R14, DNS) does not address it.
2. **claude.ai connectors probably reach `/login` boxes.** Every Anthropic host (api., mcp-proxy., platform., claude.ai, claude.com) resolves to 160.79.104.10, which is already allowlisted. That is why `/login` works, and it also means the connector proxy is reachable. Any connectors enabled on the account are exposed. `disableClaudeAiConnectors` exists only in the seal plan's unbuilt managed file, and the current docs say `true` is honored from any settings scope, so one line in `agent/settings.json` closes it now. Not observed directly (daemon off): verify with `/mcp` in a box.
3. **The bump changes more than the model.** A rebuild re-seeds compound-engineering from upstream HEAD, which has been restructured into 37 root-level ce-* skills. claude.ai plugin and skill sync is on by default for claude.ai sign-ins from 2.1.275; `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` suppresses it today. The 200-spawns-per-session cap, present at the pin, is removed in 2.1.224. The 5.5 models default to medium effort. At the pin, `claude -w` can delete a worktree and its branch at exit (fixed in 2.1.304).
4. **The data-loss path is one step away.** The daemon is stopped, so every box is stopped. `up` then says "'claude-box down <key>' first, or attach" (`bin/claude-box:119`), `attach` refuses a stopped box (`:184`), and `down` runs `docker rm -f -v` (`:303`), which deletes `/workspace`.
5. **Go may be broken in the box.** `GOTOOLCHAIN=local` with Go 1.23.4 rejects any module whose `go.mod` declares a newer `go` line (current releases are 1.26 and 1.27). proxy.golang.org, sum.golang.org and crates rotate IPs per query, so the boot-time snapshot can miss them. Not verified in a container.
6. **The PATH defect has a second entry point.** A root `docker exec` inherits the image PATH, so it would run an agent-planted `ipset` or `bash` from `~/go/bin`.
7. **Errata.** `disableSideloadFlags` is present at 2.1.221, so the seal premise holds. `claude agents --json` and `claude auth status` already exist at the pin. The OAuth endpoints have been unchanged since 2.1.7, so the hosts are not missing. The retry watchdog's fail-fast on spend limits arrived in 2.1.239, not earlier.

### What the evidence supports

- **Strong:** use the current model generation. Keep always-loaded instructions short, human-written and limited to what the agent cannot infer (the verify command first). LLM-written context files cost about 20% more for no gain. Put rules that must hold in deny rules and hooks, not prose. Verify inside the agent's loop. A stale or subpar plan does worse than no plan (16,991 SWE-bench trajectories). Curated skills help (+16.4 pp); self-written ones do not.
- **Moderate:** one worktree per parallel task, with concurrency capped at human review capacity. Notify only at decision points. Size planning ceremony to the change. Pin the CLI but bump on the stable channel with a cooldown (the 8 Oct npm worm carried valid provenance).
- **Hype to discount:** plan "deepening" by many parallel agents (here, 41 agents and 467 findings produced no commits in a month), agent memory systems, "run 10–20 agents", and vendor benchmark jumps.

## Suggested order of work

1. Today: the do-regardless items, starting with the backup push.
2. Then #3's decision, and #2's guard before any box is recreated.
3. Then #1, rolled out with #2 in place.
4. Then #4's first slice.
5. #5 and #7 as small follow-ups.
6. #6's CLAUDE.md and `bin/check` before the next coding session on this repo; its CI when convenient.

## Ranked Ideas

### 1. Bump the box to current stable as one small PR, carrying the guardrails the bump itself needs
**Description:** This is one PR, ahead of the seal and of Oct1-#2's gate machinery.
- `FROM node:24-bookworm`: Node 20 is EOL, the CLI has required Node ≥ 22 since 2.1.198, and Node 22 ends in April 2027.
- `ARG CLAUDE_CODE_VERSION=2.1.311`, the stable tag, which already clears a 7-day cooldown. `build --latest` resolves `stable` with that cooldown.
- Retag the previous image `claude-box:prev` before each build, so `up --image prev` is the rollback.
- Move Go to a supported release and pin the Rust toolchain.

It also ships what the bump would otherwise change silently:
- Pin the compound-engineering seed to a commit and record it in an image label.
- Set `syncClaudeAiPlugins: false` and `syncClaudeAiSkills: false` in `agent/settings.json`, and keep `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` set.
- Add `DISABLE_UPDATES=1`.
- If you pin effort, use `effortLevel` in settings and `--effort` on headless calls, never `CLAUDE_CODE_EFFORT_LEVEL`, which outranks `/effort` (the trap seal D14 removes for `ANTHROPIC_MODEL`).
- Add a fan-out bound to replace the per-session spawn cap that disappears: workflows off by default with a per-box opt-in, plus `CLAUDE_CODE_MAX_CONCURRENT_SUBAGENTS`.
- `status` prints the pin, npm stable and the host version on one line.

Acceptance: one interactive ce-* session in a box (seeded skills present; model and effort as expected), one `-p` run, and a written list of the seal premises that changed at the new pin.
**Rationale:** This is the largest quality gain for every box session, and the cheapest modern practice there is: the current model generation. It has waited since August behind gates that cannot pass under `/login`. Each added item is something the bump changes, not scope creep.
**Downsides:** It re-baselines the seal plan, which is pinned to 2.1.221. Keys newer than stable must wait rather than break the cooldown: `blockWritesOutsideWorkingDirectories` (2.1.314), `CLAUDE_CODE_SUBAGENT_EFFORT` (2.1.316), and the `auth status` sign-out fix (2.1.317). Rolling out means recreating boxes, so #2's guard lands first. Nothing is proven until the first boot.
**Confidence:** 85%
**Complexity:** Low–Medium
**Status:** Unexplored

### 2. Nothing lost on `down`, and stopped boxes that resume instead of being destroyed
**Description:** (a) `claude-box start|open <repo>`: `docker start`, then `tmux new-session -A -s box`. `up`'s refusal message points there instead of at `down`. (b) `down` refuses when any repo or worktree under `/workspace` is dirty, has untracked files or unpushed commits, or has branches without an upstream, unless `--discard` is passed. A stopped box is scanned with `docker run --rm --volumes-from <box> --network none -u agent --entrypoint git …`. (c) `down --save` snapshots through a temporary index (`GIT_INDEX_FILE=$tmp git add -A`, `write-tree`, `commit-tree -p HEAD`); `git stash create` drops untracked files. It writes a `git bundle` that the launcher copies to `~/.claude-box/rescue/` on the host. Rescues never go to `refs/heads/*`: a branch push runs the target repo's workflows with its secrets, and untracked files may hold secrets. (d) Later: a debounced Stop-side local snapshot through #5's hook script.
**Rationale:** This delivers June's R3 ("a crash loses nothing"), which was never built for the only workflow in use. It is 40–60 lines of bash 3.2, works at the pin, and needs no new egress. A checkpoint the harness enforces replaces a README sentence ("push anything you want to keep first").
**Downsides:** It adds a few seconds to `down`. Prefer an explicit `start` over `--restart unless-stopped`, which would boot every 6 GB box with Docker Desktop and loop on a fail-closed firewall.
**Confidence:** 90%
**Complexity:** Low (Medium with the hook)
**Status:** Unexplored

### 3. Freeze Workflow B; claude-box becomes an interactive workstation
**Description:** Record the decision in the README. Move `plan`/`promote`/`run`, `orchestrator/loop.sh`, `cb-ensure-labels` and `plan-test.sh` to `contrib/` (or behind `claude-box experimental`). Keep a short **B-thaw list**: seal Phase 5 (cb-headless, cb-build-context, the headless merge-gate path, loop-test), Oct1-#3/#4/#5/#7, and this run's B-only candidates (rejection rows 4, 12, 13). If issue-to-PR automation is wanted later, start from a Claude Code cloud scheduled task on `issues.labeled`: the git proxy holds the token, pushes go to `claude/` branches, and it runs on the subscription. Avoid claude-code-action, which needs a one-year setup-token in GitHub secrets.
**Rationale:** Deleting surface is the cheapest hardening. B carries the riskiest pieces: a many-repo PAT used for unattended pushes, unreviewed stacking on `agent/integration`, and prose-grepped gates. It also carries most of the unbuilt backlog, about a third of the seal plan and four of Oct 1's seven survivors. With B frozen, any stored setup-token can be revoked.
**Downsides:** It reverses the June "prompt-selected modes" framing and seal D31, and narrows R11. The hosted alternative is a research preview, has no documented label filter, and puts the repo in Anthropic's VM.
**Confidence:** 85%
**Complexity:** Low
**Status:** Unexplored

### 4. Ship the seal as small slices, starting with the root-stage PATH fix
**Description:** Mark the seal plan's frontmatter "reference; ships in slices" and add a one-paragraph amendment note rather than editing the plan.
- **S1:** an explicit system PATH and `#!/bin/bash` in the root stage, with Go/Cargo user bins added only in the agent's shell, after the system directories. Delete the unused sudo grant. This is a few lines plus probe (a), is version-independent, and also covers the root `docker exec` entry point.
- **S2:** the managed CLAUDE.md (R7), early and written by hand, at most 25 lines, holding only what the agent cannot see: egress is an IP snapshot taken at boot; `/tmp` is noexec, so build under `/workspace`; no apt, `npm -g` or pip (`go install` and `cargo install` land in home bins); `down` deletes unpushed work until #2 ships; a blocked host means stop and report. The pinned binary loads `/etc/claude-code/CLAUDE.md` first.
- **S3 and S4:** managed deny rules, then the home-volume rewrite and boot report, as planned. `blockWritesOutsideWorkingDirectories` waits for stable ≥ 2.1.314.
- **Before the network slice:** spend one evening on the Docker Sandboxes spike that Oct 1's rejection #10 itself proposed. `sbx` now runs on macOS without Docker Desktop, and its domain-based proxy is the only option found that closes finding 1. Make a go/no-go call on: `/login` persists, re-attach works, plugin seeding through a kit, and a policy as narrow as `init-firewall.sh`.
**Rationale:** The most severe defect, a shim in `~/go/bin` running as root at the next boot before the firewall exists, is a few lines of fix. It has waited 36 days because it is bundled with four other phases. The best evidence on plans says stale or oversized plans hurt.
**Downsides:** Each slice needs its own COPY list and must keep the launcher and image in lockstep (D25). The spike can grow into a migration, so keep it to one evening with a written verdict.
**Confidence:** 80%
**Complexity:** Low per slice
**Status:** Unexplored (the plan exists; this changes how it ships)

### 5. Attention signals for box sessions
**Description:** Step 1, near zero code: turn on Claude Code's own notification channel inside the box (check the key name at the pin) and tmux passthrough (`allow-passthrough on`, `bell-action any`), so attached terminal tabs alert the way host sessions do. Step 2: one image-owned hook script for SessionStart, UserPromptSubmit, Notification, Stop, StopFailure and SessionEnd, plus PreToolUse(AskUserQuestion). It writes one state line per session (working / waiting / done / failed, with timestamp and cwd) and renames the tmux window; `status` gains a STATE column. Step 3, optional: a host `claude-box watch` that calls `osascript` or a terminal notification CLI when a box starts waiting or finishes. Recording hooks fail open. They live in `agent/settings.json` now (merged at boot) and move to the managed file with S3. Later Stop-side actions are added to this one ordered script rather than as hooks that run in parallel.
**Rationale:** Host sessions can report hook events to a terminal's agent status, and box sessions are invisible to it. A detached box waiting on AskUserQuestion, which is never auto-approved even in bypass mode, sits idle unseen. This works at the pin, with no egress and no transcript leaving the Mac. That is why it is preferred over Remote Control (rejection row 2).
**Downsides:** Detached sessions need Step 3's poller (one `docker exec` per box per poll). Idle-prompt notifications false-fire before 2.1.288.
**Confidence:** 80%
**Complexity:** Low
**Status:** Unexplored

### 6. Give the repo that builds an AI sandbox the basics of AI-assisted development
**Description:**
1. Back up (see do-regardless).
2. A root CLAUDE.md of at most 25 lines, written by the owner, not generated: the verify command `bin/check`; `bin/` runs on macOS `/bin/bash` 3.2; `agent/` is box payload, not instructions for this repo; never read `secrets/`; don't start Docker or run `claude -p` unasked; the CLI pin decides which models the box can run; deepening is at most one pass and 10 agents.
3. `bin/check`, with no daemon and no network: `bash -n`, shellcheck, hadolint, `jq -e`, `/bin/bash bin/claude-box help`, and a grep for bash-4-only constructs, which `bash -n` does not catch.
4. A committed `.claude/settings.json` that denies `Read(secrets/**)`, with an optional PostToolUse lint-on-edit hook.
5. CI: `bin/check`, an image build and a zero-credential boot probe on `ubuntu-24.04-arm`, plus a macOS job for bash 3.2. For freshness, pick one mechanism: Renovate (stable tag, 7-day age) or #1's status line.
6. Seed `docs/solutions/` with the hard-won fixes: the SEED_DIR installPath bug, iptables-legacy on LinuxKit, and the noexec `/tmp` toolchain TMPDIRs.

**Rationale:** Four months of fixes live on one disk. The dev agent has no verify command, no in-loop feedback and no guard on `secrets/`. CI provides checks without a local Docker daemon.
**Downsides:** CI proves Linux behaviour only: not LinuxKit iptables, not secrets-mount ownership, nothing that needs a login.
**Confidence:** 85%
**Complexity:** Low
**Status:** Unexplored

### 7. Many Claudes in one box with native worktrees (after #1)
**Description:** Rewrite the README's "Running more sessions": a second Claude on the same repo is a tmux window running `claude -w <task>`, not `up --name work2`. Optionally add a 10-line `claude-box task` wrapper. Use a second container only for a different repo or trust level. The entrypoint adds `.claude/worktrees/` to `.git/info/exclude`, and #2's guard scans worktrees. This needs ≥ 2.1.304 (the exit-deletion fix), which #1 delivers.
**Rationale:** Today's advice costs another clone, 6 GB, 3 CPUs and a browser `/login`; a worktree shares all of them. One worktree per task is the documented practice. Concurrency is capped at review capacity, which is a choice, not a measured number.
**Downsides:** Sessions share the home volume, network policy and memory limit, so this suits work at the same trust level only.
**Confidence:** 80%
**Complexity:** Low
**Status:** Unexplored

## Do these regardless

1. **Back up now:** create a private remote, commit the August fixes as two commits and the October docs as a third, and push. First make sure no box's GitHub token can write this repo; the README suggests "All repositories".
2. **Add `"disableClaudeAiConnectors": true`** to `agent/settings.json` and rebuild (finding 2).
3. **Correct the README:** "No exfiltration" is false (finding 1). "Claude can't touch your Mac or escape" overstates a shared VM that sees `/Users` by default. The `/compound` hint is stale (the stages are `/ce-*` skills). The Models section should say the pin also limits which models exist (`claude-fable-5` is the newest Fable the 2.1.221 pin can run). secrets/README.md wrongly says the PAT is for "ONE repo" and that `gh` is authenticated "via stdin".
4. **Still open from Oct 1:** upgrade Docker Desktop. Set the account's monthly usage-credit limit; after #1 it is the only hard bound on total agents and spend. Revoke any stored setup-token once B is frozen.

## Rejection Summary

| # | Idea | Reason |
|---|------|--------|
| 1 | Rolling-stable channel (launchd rebuild, requiredMinimumVersion, model-id pin) | Merged into #1. Its useful core is a few lines; `requiredMinimumVersion` cannot be violated in a fixed-version image; stable is already older than any cooldown; a launchd rebuild needs a running Docker daemon. |
| 2 | Remote Control + phone push (`up --remote`) | Deferred. It needs ≥ 2.1.283, and `DISABLE_TELEMETRY` still blocks flags, so the stated mechanism was wrong. Pre-trusting `/workspace` would remove the trust dialog that seal R12/R13 rely on. It opens an inbound instruction channel into a bypass box holding a PAT, and transcripts are stored by Anthropic. Local tooling is preferred (#5). If wanted later: `claude --remote-control` after #1, owner-trusted repos only. |
| 3 | `/login` as the first-class auth path | Mostly already seal D10/D19 plus its allowlist and docs work. The missing-host risk is not live (shared IP). Polling `auth status` can sign a box out below 2.1.317. The urgent piece is do-regardless item 2. |
| 4 | Definition-of-done contract for headless runs | B-thaw list. Sound if B returns: in-loop test command, Stop hook with exit 2 and `stop_hook_active`, inline `--json-schema` verdict, "stop if the tests look wrong". |
| 5 | Generated environment brief + live-limits hook | Merged into #4 S2 as a hand-written file. A generator is more machinery than a yearly-changing file warrants, and the hook cannot read the ipset without NET_ADMIN. |
| 6 | Toolchain/premises manifest + renderer + drift check | Over-engineered for about ten values. Renovate cannot run the renderer, so every bump PR would fail its own check. Drift greps live in #6's `bin/check`. |
| 7 | LSP plugins + Python (uv/ruff) pack | Split: toolchain currency is in #1. LSP waits until a box works in that language: TS LSP 6 needs Node ≥ 22.22.2, rust-analyzer needs rust-src baked in and runs build scripts and proc-macros on index, servers leaked before 2.1.269, and a second seeded plugin re-opens June's all-or-none loading (c3347d7) and the seal's "only plugin" decision. |
| 8 | Host-posture preflight + file-share narrowing | The upgrade is an owner action. macOS blocks reading Docker Desktop's settings file. Un-sharing `/Users` breaks the secrets bind mounts and other projects, so it is advice, not a feature. |
| 9 | Long-lived box health (init, allowlist refresh, health line, admission) | Mostly unmeasured. `--init` conflicts with seal D26/probe a3, a root-exec refresh inherits the agent-writable PATH, and dnsmasq conflicts with R14. Revisit if Go or crates fetches fail, or let #4's spike make it moot. |
| 10 | Repo intake (image profiles, clone strategy, trust level) | High complexity on speculation, and inotify cannot be raised per container. Keep `up --untrusted` (no gh_token, `--setting-sources user`) as a seal follow-up if third-party repos ever enter a box. |
| 11 | Go control plane for the orchestrator | B-only, and its premise is false: `loop.sh` is already testable offline with Oct 1's PATH stubs, and it runs on the image's bash 5. |
| 12 | Unattended runs that survive the Mac | B-thaw list. Wrong at the pin: watchdog fail-fast arrived in 2.1.239, `caffeinate -i` does not survive a lid close, and a branch-ref heartbeat fires push workflows. |
| 13 | Plan on host, execute in box (`up --plan`, /box-work skill) | After #1 the box runs the same models. A one-line README recipe (`docker exec -i -u agent … sh -c 'cat > …'`, since `docker cp` lands files root-owned and there is no CAP_CHOWN) covers the hand-off. |
| 14 | One hook dispatcher for everything | Merged into #5 as one ordered script that fails open. `onFailure` does not apply to Stop, and a crashing UserPromptSubmit hook would block every prompt. |
| 15 | VM-per-box backend spike (sbx / Apple container) | Merged into #4 as the gate before the network slice. Apple container dropped for now. |
| 16 | Interactive auto-mode trial; fresh-context review before merge; OTel safety-event audit | Not pursued here. Auto mode is already in the seal's future list and becomes possible after #1. Local `/code-review` already exists on the host. The audit trail waits for evidence it would change a decision. |

## Session Log

- 2026-11-06: Initial ideation for this focus. Two research agents (platform delta, 67 facts; practice landscape, 36 practices and 13 hype items), then six framed ideators produced 49 raw ideas, merged into 23 candidates (two of them orchestrator syntheses) and attacked by five critics; 7 survived. 13 agents in total. External research was a deliberate departure from the workflow default, as on Oct 1. Nothing ran in a container and no model calls were made. Findings 1 (egress porosity, checked with `curl --resolve` from the host) and 2 (connector scope, checked against the settings docs) were confirmed by the orchestrator. One critic's grep matched `secrets/README.md` (documentation); no credential file was opened.
- 2026-11-06: Do-regardless items 2 and 3 applied locally, not committed: `disableClaudeAiConnectors: true` in `agent/settings.json` (it takes effect at the next `build` + new box, or by adding the key to an existing box's `~/.claude/settings.json`); README security claims, a known-limits section, `/ce` hints, the `/login` option and the model-pin note; the `secrets/README.md` token-scope and storage text.
