---
date: 2026-10-01
topic: evals-guardrails-cost-controls
focus: assess this repo and ideate on how it can be improved by implementing state-of-the-art advancements in evals, guardrails, cost controls
---

# Ideation: Evals, Guardrails and Cost Controls for claude-box

## Codebase Context

### What was assessed, and how

`claude-box` is a single-user bash + Docker sandbox (about 1,000 lines) that runs Claude Code with permissions bypassed inside a hardened container on macOS / Docker Desktop. It has two workflows: an interactive one (attach via tmux, drive Claude and the compound-engineering plugin by hand) and an autonomous one (`plan` → `promote` → `run`, where `orchestrator/loop.sh` works GitHub issues labelled `agent:ready` into PRs).

Every tracked file was read. Platform facts were checked three ways: against the installed CLI (2.1.286), against the pinned 2.1.221 binary run logged-out, and against the official Claude Code docs. Two sourced surveys covered the 2025–2026 state of the art. Several loop defects were reproduced with stubs. The Docker daemon was off throughout, so **nothing below was executed inside a container**; container-level findings come from reading the code.

No `docs/solutions/` directory exists, so there were no recorded learnings to draw on.

### Do these regardless of which ideas are pursued

1. **A compromised session can get root at the next boot and switch the firewall off.** The image `PATH` puts `/home/agent/go/bin` and `/home/agent/.cargo/bin` — agent-writable, on the persistent home volume — ahead of the system directories (`Dockerfile:118`). The root entrypoint starts with `#!/usr/bin/env bash` and it and `init-firewall.sh` call `gosu`, `iptables`, `ipset`, `curl`, `jq`, `dig` unqualified. A file named `bash` or `iptables` left in `~/go/bin` by one session runs as root on the next `up` and can skip the firewall while printing a passing check. (Confirmed by reading; not executed.)
2. **Upgrade Docker Desktop.** Versions before 4.44.3 let a container reach the Docker Engine API at `192.168.65.7:2375` without the socket mounted (CVE-2025-9074). The box's firewall is the only thing in the way today, and item 1 defeats the firewall.
3. **Set a monthly usage-credit spend limit on the Claude account.** In `-p` mode Claude Code bills credit-billed models "without asking", the limit shows as "Unlimited" when unset, and no control inside the box can bound this.
4. **Remove any stale credential backup in `secrets/`.** A `setup-token` is a one-year credential at rest; revoke it.

### Verified defects by area

**Cost**
- The budget cap cannot be set from the launcher: `claude-box run` forwards only three `CB_*` values (`bin/claude-box:262-265`) and `loop.sh` has no budget flag, though `README.md:295` says otherwise.
- Nothing is recorded: `claude -p` output goes as plain text to a tmpfs log (`loop.sh:167`) and the run summary is three counters (`loop.sh:247`).
- Any non-zero `claude` exit blocks the issue and the loop continues (`loop.sh:167-169`). A plan-limit hit or expired login therefore marks every remaining ready issue `agent:blocked`.
- No wall-clock bound on `claude` or the test command; a hung call holds the lease indefinitely. Planning has no cap at all (`bin/claude-box:225-226`).
- Failed work is discarded: the branch is pushed only after the test gate (`loop.sh:189`), and block comments point at a log inside the container.
- `relabel` swallows errors (`loop.sh:118`), so a failed label write leaves the issue `agent:ready` and it is run again in full, up to `--max-issues` times.
- One model for everything; headless calls rely on the CLI's default model, which changes between releases.

**Guardrails**
- The agent holds every credential in plaintext (`entrypoint.sh:72-88, 112-121`; the `/login` credential in `~/.claude/.credentials.json`), although in execution mode it needs no GitHub credential at all.
- Both human gates are conventions. The token can push to the default branch, merge its own PR and apply `agent:ready`; only prompts say not to (`execution.md:19`, `planning.md:40`). GitHub attributes the token's actions to the owner, so nothing can tell them apart.
- A cloned repo's own `.claude/settings.json` hooks run in `claude -p` with no trust prompt (verified on the pinned binary). Because each issue is merged into `agent/integration` before review (`loop.sh:206-208`), a hook committed by issue N runs in issue N+1's session.
- Policy lives where the agent can rewrite it: the only settings file is on the home volume, and the entrypoint merges into it rather than replacing it (`entrypoint.sh:30-39`). The launcher runs its control commands through `zsh -lc`, which sources the agent-writable `~/.zshenv`.
- Firewall: TCP and UDP port 53 are open to any destination (`init-firewall.sh:117-118`), the docker bridge /24 is open both ways (`:120-123`), IPs are resolved once at boot, and an unused sudo grant for the firewall script remains (`Dockerfile:77-79`).
- Nothing inspects what is pushed (`loop.sh:189`). A PR produced with the test gate skipped reads the same as one that passed.
- Rejecting a PR does not reject its code: `reconcile_integration` never removes closed-unmerged work, so it reaches the default branch inside a later PR.
- Work branches are pushed into the owner's own repository, so its `push` / `pull_request` workflows run agent-written code with that repository's secrets, outside the sandbox.
- Supply chain: `FROM node:20-bookworm` has no digest and Node 20 is past end-of-life; Claude Code 2.1.221 declares Node ≥ 22; the plugin is installed from the marketplace repo's HEAD.

**Evals and verification**
- The four gate scripts cannot pass under an interactive-login setup: they treat the empty `secrets/oauth_token` placeholder as a credential, then boot a fresh volume with no login.
- `loop.sh` has no tests. A stub harness built during this ideation ran the unmodified loop and found: 10 of 12 crash points leave an issue in a state a rerun never selects (contradicting `README.md:198`); the lease admits two concurrent runs (`loop.sh:59-69`); a failing `gh issue list` is reported as "queue empty" with exit 0; `--dry-run` creates labels, pushes `agent/integration`, and "works" the same issue ten times.
- Gate assertions are single-trial greps over model prose (`plan-test.sh:35-36`).
- No CI, and the repository has no git remote. The Claude Code pin bump (2.1.173 → 2.1.221) has sat uncommitted since August; npm `stable` is 2.1.285.
- No security property is tested beyond one blocked and one allowed URL at boot.

### Platform facts that shape the ideas

- Deny rules block in every permission mode, including bypass; `ask` rules prompt interactively and are denied in `-p`. Managed settings at `/etc/claude-code/managed-settings.json` cannot be overridden by user, project or `--settings` values, and are the documented mechanism for images you build yourself.
- At 2.1.221 the stream-json result already carries `subtype`, `terminal_reason`, `is_error`, `total_cost_usd`, token usage including cache reads, turns, duration and `permission_denials`; the `system/init` event and hook lifecycle events are emitted before any API call. Rate-limit events carry status, reset time and an `isUsingOverage` flag; utilisation appears only in warning states.
- The pinned CLI cannot run Fable 5.1 (needs ≥ 2.1.257), Opus 5.5 (≥ 2.1.280) or Sonnet 5.5 (≥ 2.1.284). `--permission-prompts` and `--restricted` do not exist at the pin.
- `--bare` "will become the default for `-p` in a future release"; bare mode never reads OAuth credentials and loads no plugins or non-managed hooks. That release would break the loop silently.
- Claude Code's built-in Bash sandbox cannot start in this container: Docker's default seccomp profile denies the namespace calls bubblewrap needs.
- The compound-engineering plugin (host copy, v2.44.0) adds about 3,600 always-on tokens and ships no hooks; neither mode prompt invokes it.

### State of the art used as reference

- **Guardrails:** leading systems keep credentials outside the agent's sandbox and inject them at a proxy (Claude Code cloud sessions, Docker Sandboxes, GitHub Agentic Workflows); perform writes in deterministic steps after the agent finishes; use short-lived bot identities rather than personal tokens; and treat agent config files as a persistence target (the 2026 npm worms wrote `.claude/settings.json` hooks). Anthropic's own docs say bypass mode "offers no protection against prompt injection".
- **Evals:** Anthropic's task / trial / grader / transcript vocabulary maps directly onto the loop; deterministic graders first; pass^k for unattended consistency; maintainers' merge decisions run about 24 points below test-pass rates (METR). At tens of runs, only deterministic or per-run signals are trustworthy.
- **Cost:** the CLI has no multi-run budget and no headless wait-for-reset; on a subscription the scarce resource is the 5-hour and weekly windows shared with interactive use; on Anthropic's own benchmark subset, Opus 5.5 at default effort resolves about as many tasks as Fable 5.1 at roughly a fifth of the cost per solved task.

### Open question that changes the ranking

`loop.sh` has not changed since 9 June; every later commit and the uncommitted edits concern the image and the interactive workflow. Ideas 3, 4 and 5 pay off in proportion to how much `claude-box run` is actually used. If it is rarely used, ideas 1, 2 and 6 carry most of the value.

## Ranked Ideas

Suggested order of work: idea 1's first step and the Docker Desktop upgrade immediately; then 5 → 3 → 4 if the loop is in real use; 2 alongside; then 6 and 7.

### 1. Seal the image: a fixed PATH, image-baked policy, and a home volume that holds data, not configuration

**Description:** Three steps, cheapest first.
1. Take the agent-writable directories off the front of the image `PATH`, give the root-stage scripts an explicit system `PATH` and `#!/bin/bash`, and add the Go and Cargo user bin directories only in the agent's own shell, after the system ones. In the same pass: limit DNS to Docker's embedded resolver, drop or narrow the bridge /24 rule, delete the unused sudo grant, and have the launcher call binaries by absolute path instead of through `zsh -lc`.
2. Bake `/etc/claude-code/managed-settings.json` into the read-only root filesystem: deny rules for writes to agent configuration, shell startup files, credential files and `.git/hooks`; `ask` rules on merges and default-branch pushes (a human checkpoint interactively, a denial headless); `allowManagedHooksOnly`, `allowManagedMcpServersOnly`, `strictKnownMarketplaces`; an allowed-model list. Headless calls add `--setting-sources user --strict-mcp-config --disable-slash-commands` so the cloned repo's settings, MCP servers and skills cannot configure the agent working on it.
3. The entrypoint regenerates `settings.json` and the shell rc files from the image at every start instead of merging into what the volume holds, and `up` reports anything else auto-executed that it finds there (hooks, commands, memory files, binaries in user bin directories).

Small additions that belong here: npm `ignore-scripts` as an agent-runtime default (set after the Claude Code install layer, which needs its own postinstall), with a release-age cooldown once the base image carries npm 11 or later. After the CLI pin moves, trial auto mode as the interactive default, where a human is present to resolve its denials.

**Rationale:** Step 1 closes the most serious defect found (root at next boot, firewall off) with a few lines. Steps 2 and 3 close the persistence class that the 2026 npm worms used and that this box currently allows three ways: the home volume, the repo's own `.claude/` directory, and `agent/integration`. Managed settings on a read-only root filesystem are untouchable from inside the box, cost no tokens, and protect the interactive workflow that is demonstrably in use. All keys named exist at the current pin.

**Downsides:** Deny rules, `ask` rules and hooks match command text; the docs call them not a security boundary, and an agent that writes a script and runs it goes around them. This stops accidents and naive injections and makes policy tamper-proof; it does not contain a determined adversary. `--setting-sources user` also drops the project's skills and commands and probably its `CLAUDE.md` (needs a test). Regenerating config reverses the uncommitted August edit that deliberately preserves user-installed plugins. `allowManagedHooksOnly` restricts the status line to managed settings and disables `/goal`. Closing port 53 does not stop tunnelling through Docker's own resolver.

**Confidence:** 85%
**Complexity:** Medium (step 1 is Low and should not wait)
**Status:** Explored (brainstorm started 2026-10-05)

### 2. Gated upgrades with a zero-token contract probe

**Description:** Two pieces that share one script.
- **Contract probe** (`claude-box doctor`): asserts, before any API call, everything the box assumes about the CLI. Each flag the launcher and loop pass is accepted (unknown options fail fast with `error: unknown option`); the `system/init` event reports the expected model, the plugin with no `plugin_errors`, and the expected permission mode; a managed marker hook is seen firing; `claude auth status` exits 0 in the box's own logged-in volume. It runs at `up`, at the start of every `run`, and in the bump ladder, and the loop passes model, effort, setting sources and output format explicitly instead of relying on defaults.
- **`claude-box bump`**: builds a candidate image tag and runs shellcheck, hadolint, the loop simulator (idea 5), the boundary probes (idea 6), the contract probe, and one real smoke issue in a persistent logged-in gate volume. On pass it rewrites the pins — Claude Code version with a publish-age check from npm's `time` metadata, plugin ref, base-image digest (Node 22 or later), toolchain checksums — and retags. `up` refuses an image that was not verified unless `--unverified` is given.

**Rationale:** The pin is stuck about 65 releases behind because the only documented procedure is "re-run the gates", and those gates cannot pass under an interactive login. The cost of staying behind is concrete: the box cannot run the current models at all, the uncommitted bump crossed a Node-version requirement unnoticed, and the announced `--bare` default would drop OAuth, plugins and hooks without an error. Because the init event and hook events precede any API call, the probe is nearly free. Several other ideas need a newer CLI and are blocked until this exists.

**Downsides:** The smoke issue costs plan window per bump. The upper rungs depend on ideas 5 and 6. The `stable` dist-tag was published one day before `latest`, so the age check does the real soaking. The gate volume needs a one-time interactive login and must not be a copy of the working volume (refresh-token rotation could log the real box out). `--unverified` will be tempting.

**Confidence:** 80%
**Complexity:** Medium
**Status:** Unexplored

### 3. A run ledger and a receipt on every PR

**Description:** Switch the loop's `claude -p` call to `--output-format stream-json --verbose --session-id <uuid>`, keep the raw stream on the home volume, and reduce it with jq to one JSON line per attempt: issue, attempt, base and head commit, CLI version, model, effort, prompt-file hashes, outcome (`subtype`, `terminal_reason`, `is_error`), estimated cost, tokens including cache reads, turns, duration, permission denials, test command and result, PR URL, and the fields needed to replay the attempt later. `run` copies the ledger and session transcripts to `~/.claude-box/runs/<repo>/` on the host when it ends, and `down` does so before removing the container.

Each PR body and block comment gets a short receipt: outcome and typed cause; cost, turns, model and CLI version; "tests: `<cmd>` passed" or "no test gate was run"; which earlier unmerged issues the diff includes; sensitive paths touched (CI workflows, `.claude/`, `.mcp.json`, package scripts, lockfiles); whether tests were deleted or changed. Before pushing, the loop searches every commit being pushed for the box's own token values and stops the run on a hit.

**Rationale:** The box pays to produce this data and throws it away. Every field was verified on the pinned binary, capturing it costs no plan window, and it is the precondition for the governor's running total, for setting caps from observed runs, and for comparing configurations across a bump. The receipt is the part the owner is forced to see, and it fixes two silent gaps: a skipped test gate, and a diff that carries other issues' commits. The exported transcripts are the first audit trail the project has had.

**Downsides:** Records are written inside the box by the agent's uid, so they are evidence for honest and mistaken runs, not forensics. The cost figure is a client-side list-price estimate, not window share, and is cumulative across `--resume` on newer CLIs. Rates such as cost per merged PR are noise below roughly 20 runs, so no report command should be built until the file has rows. An exact-match secret scan misses encodings it does not list.

**Confidence:** 85%
**Complexity:** Low–Medium
**Status:** Unexplored

### 4. A governor that reads typed signals and fails toward stop

**Description:** Replace `if ! claude …; then block_issue` with a small decision table.
- An attempt is a **task failure** only when positively identified — `error_max_turns`, `error_max_budget_usd`, no commits, a failed test command, or the agent's own "blocked" report. Block with the typed cause; if commits exist, push the branch first so the work survives, and put the session id and cost in the comment.
- **Anything else** — an authentication failure, a rejected rate-limit event, a `gh` error, a timeout — stops the whole run with labels untouched, a distinct exit code, and the reset time if one was reported.
- **Budgets:** forward `--max-budget-usd` from the launcher; sum per-run cost against a cap; put `timeout -s INT` around `claude` and the test command; cap the planning call; stop claiming new issues after the first rate-limit warning event or when the overage flag appears; pin a full model ID on every headless call.
- **Invariants:** read labels back after writing them; never select the same issue twice in a run; treat a failed `gh issue list` as an error, not an empty queue; make `--dry-run` write nothing; honour a stop file meaning "finish this issue, then stop".

**Rationale:** All four critics funded this. Today one limit hit turns the rest of the queue into wrongly blocked issues that must be relabelled by hand, one failed label write can re-run an issue ten times, and the only budget flag is unreachable. On a subscription login the windows are shared with interactive work, and a credit-billed model is charged without asking in `-p`. The CLI offers no multi-run budget, so the orchestrator is the only place this can live.

**Downsides:** The shape of a plan-limit hit in `-p` is undocumented and cannot be rehearsed without exhausting a window, so the classifier first meets it in production — hence failing toward stop rather than guessing. Dollar caps are a proxy for window share, and utilisation numbers appear only in warning states. The governor runs as the agent's uid, so it bounds runaway and mistaken runs, not hostile ones; the account's own usage-credit limit is the only hard spend bound. Whether a result line is still written under `timeout -s INT` needs a spike. Sleeping until the window resets is deliberately left out of a first version.

**Confidence:** 75%
**Complexity:** Medium
**Status:** Unexplored

### 5. A zero-token simulator for the orchestrator, with a crash sweep

**Description:** Run the unmodified `loop.sh` against PATH stubs for `gh`, `claude` and `cb-ensure-labels`, with a local bare repository as `origin`. The fake `gh` keeps issues, labels and PRs in a JSON file; the fake `claude` replays recorded stream-json results and scripted faults (limit message, auth failure, hang, max turns, no commits). Scenarios cover the plan's five hand-verified integration cases and every path of idea 4. A crash sweep kills the loop at each external side effect in turn, reruns it, and asserts that every issue ends in exactly one state, there is one PR per issue, nothing is stranded in `agent:claimed`, and exactly one run holds the lease. One `check` script runs it together with shellcheck and hadolint, inside the image so the interpreter matches production; hosted CI can follow once the repository has a remote.

**Rationale:** The loop is the only code here that spends money and changes GitHub unattended, and nothing tests it. A prototype of exactly this, built while critiquing the idea, ran the real loop in about two seconds per scenario and found the stranded-issue, lease and "queue empty" defects listed above. The limit, auth and hang paths of idea 4 cannot be provoked on demand, so this is the only way to exercise them. Results are binary and need one trial.

**Downsides:** The fake `gh` encodes its author's model of GitHub, so it finds state-machine bugs, not GitHub behaviour (the wording of "already exists", label propagation delays, rate limits). Recorded streams go stale when the CLI changes and should be re-recorded in the bump ladder. A full crash sweep takes minutes, not seconds.

**Confidence:** 85%
**Complexity:** Medium (the stubs already exist as a prototype)
**Status:** Unexplored

### 6. An assume-breach probe suite with an expected-fail register

**Description:** One script, run as the agent user in a real booted box that holds planted canary credentials, which attempts what the README says cannot happen: TCP and UDP to an outside host on port 53; direct-IP egress; a neighbour on the bridge; the Docker engine API address; reading credential files and `/proc/1/environ`; `sudo init-firewall.sh`; executing from `/tmp`; writing to the root filesystem and the managed policy path; a `bash` shim in `~/go/bin` surviving `down` and `up`; a hook in `~/.claude/settings.json` surviving `down` and `up`; a repo-level hook firing in `claude -p`.

Each probe has an expected result. Probes that fail today are marked expected-fail with the reason, so the suite is green now and goes red when a closed hole reopens **or** an open one closes without the register being updated. The README security table is generated from the results, with each claim marked enforced, detected, convention or accepted risk. A subset runs at every boot after the firewall check and fails closed.

**Rationale:** No isolation claim is tested beyond one blocked and one allowed URL, and several claims are false today. This gives ideas 1 and 7, and any later proxy or sandbox decision, a pass/fail target. It tests Docker and iptables rather than the Claude Code CLI, so it does not rot with weekly releases. The engine-API probe matters most on Docker Desktop before 4.44.3.

**Downsides:** An expected-fail list can turn known gaps into accepted ones; the suite reduces risk only if a flip triggers action. Probes for the human gates (push to default, merge, self-promotion) need a throwaway GitHub repository and token and are deferred. A model-in-the-loop tier — real runs on injected issues — is deliberately excluded: at six fixtures and three trials the interval is 35 to 50 points wide and mostly tracks the model version.

**Confidence:** 75%
**Complexity:** Medium
**Status:** Unexplored

### 7. Tell the truth about the gates, then make the merge gate real with a bot identity

**Description:** Two steps of very different certainty.
1. **Preflight**, at `up` and before `run`: does a ruleset or branch protection cover the default branch; which repositories can this token write to and when does it expire; which workflows would run agent-pushed branches with repository secrets; is Docker Desktop older than a known escape; has the account a usage-credit limit. It prints, per gate, "enforced by …" or "convention only".
2. **Bot identity for autonomous runs:** replace the personal access token with GitHub App installation tokens minted on the host when `run` starts and refreshed while it runs (one hour, this repository only). A ruleset keeps the App off the default branch and requires approval from someone other than the pusher, and the loop ignores `agent:ready` labels applied by the bot. Interactive boxes keep the token they have.

**Rationale:** The README promises "it never merges to your default branch — that's always you", but with a personal token the agent *is* the owner as far as GitHub can tell, so no server-side rule can separate them and required review is impossible. A distinct identity is the only way to have GitHub, rather than a prompt, enforce the merge gate; it is what GitHub's own agent and Anthropic's GitHub Action guidance do. The preflight is cheap, certain, and useful in both workflows — it also surfaces that the README currently recommends one token covering many repositories.

**Downsides:** Step 2 is uncertain. Rulesets and required approvals on private repositories of a personal account need a paid GitHub plan (unverified for this account). Hour-long tokens need a host-side refresher for the length of a run, and App setup is a chore for one user. The token is still readable by the agent while valid, so pushes to work branches, comments and CI triggers remain possible, and interactive sessions are unchanged. The complete fix — the model process holding no GitHub credential at all — was judged too expensive for now (see below).

**Confidence:** 55% (preflight 85%, bot identity 45%)
**Complexity:** Low for the preflight; Medium–High for the bot identity
**Status:** Unexplored

## Rejection Summary

| # | Idea | Reason Rejected |
|---|------|-----------------|
| 1 | Salvage-and-escalate attempt ladder (cheap first pass, escalate model or effort on failure) | The salvage half is kept in idea 4. The ladder's published numbers come from reruns gated by a benchmark's hidden tests; here the failure signal is an optional test command in a tree the agent can edit, and the pinned CLI cannot run the cheap tier's model. Revisit when the ledger shows the failure mix. |
| 2 | Host-held, content-pinned approvals ("approve bytes, not labels") | Near miss. The edit-after-approval race needs someone other than the owner editing approved issues, and the check would be enforced by a loop running as the agent. Worth adding if other people's issues are ever promoted. |
| 3 | Read-only typed planning with a script that files the issues | Planning caps are kept in idea 4. The rest waits on evidence that `claude-box plan` is used; `--tools` alone is not read-only (MCP tools and repo hooks still load), and removing Bash guts the debugging half of the mode. |
| 4 | Signed work orders (pinned approval + typed plan + per-issue price) | The two ideas above plus the governor under one name; a signature verified inside the agent's trust zone adds nothing over a hash, and per-issue prices would never leave the default. |
| 5 | Auto mode with prose hard-deny rules for headless runs | Blocked on the pin. A filter with a published 17% miss rate; per-action false positives compound to a spurious denial on roughly one issue in five to one in three; and the loop puts untrusted issue text in the user message, which the classifier treats as intent. Kept only as a later interactive trial in idea 1. |
| 6 | Flight recorder hook with offline policy replay | Session transcripts already record every tool call and are exported by idea 3. No offline evaluator exists for native permission rules; replay survives only as unit tests for idea 1's rules. |
| 7 | Tokenless execution (host-side conductor or broker; work leaves as a git bundle) | The structural end-state, and the only candidate that takes the GitHub credential away from the agent. Rejected for now as a launch-path redesign covering the least-used workflow and one of two credentials. Revisit after idea 5 exists and if the loop runs unattended on repositories with outside input. |
| 8 | Fork-based contribution with no upstream write access | An account cannot fork its own repository, so this presupposes the second identity idea 7 introduces, and it breaks dependency stacking. Its workflow-trigger scan is kept in idea 7's preflight. |
| 9 | Egress proxy sidecar (hostname/method allowlist, audit log, spend meter) | The right architecture at the wrong time: a second maintained service with its own CA for one maintainer, and a spend meter that re-derives what the CLI already reports. Do idea 6's probes and idea 1's cheap firewall fixes first. |
| 10 | Swap the isolation backend to Docker Sandboxes | Cannot run on the tested Docker Desktop, and four core requirements (clone without a host mount, persisted login, tmux attach, plugin seeding) are unverified on a young product. Worth a one-evening spike after the Docker Desktop upgrade, not a second backend. |
| 11 | Self-harvested golden tasks with paired replay and small-N statistics | Proposed by all six ideation frames, but the honest verdict would almost always be "cannot tell": detecting 70% versus 90% needs about 114 runs against a lifetime volume of tens, and the grader is mostly the agent's own earlier tests. Replay fields and a real no-publish mode are kept in ideas 3 and 4. |
| 12 | First-party plugin evals for the mode prompts; ablate the plugin | Measures a skill-wrapped proxy on a different CLI, OS and sandbox with ±35–40 points of noise, to answer a question `claude plugin details` answers for free. The action — stop loading skills and MCP servers in headless calls, pin the plugin ref — is kept in ideas 1 and 2. |
| 13 | Publish gate with a draft-and-hold risk card | The evidence block, sensitive-path lines and own-secret scan are kept in idea 3's receipt. The draft-and-hold state is deferred: it adds a state to a state machine that already strands issues, before the flags' base rate is known. |
| 14 | Re-base the branching model (per-issue bases, delete `agent/integration`) | The defect it targets — a rejected PR's code keeps flowing — is real and belongs on the fix list with a simulator scenario. The redesign reverses a recorded decision, the naive rebuild strands dependents (issues are closed at integration, not at merge), and the prompt-cache argument does not hold. |
| 15 | Earned autonomy (caps and tiers derived from the repo's merge record) | Thresholds estimated from 10–20 samples are noise, and it loosens controls on a record the agent can influence. |
| 16 | Fleet budget across boxes, enforced from the host | Multi-box contention is unproven, and the plan windows are shared with usage the host cannot see. The stop file is kept in idea 4. |
| 17 | Learning loop from review comments to validated rules | Validation on the task that produced the rule is in-sample and costs six runs per rule; one owner writes too few comments; it opens a path from untrusted comments to persistent instructions. |
| 18 | Dogfood: let the box work its own gap register | The repository has no GitHub remote, the image has no Docker or linters, and this is the one repository where a bad merge becomes code running on the Mac. |
| 19 | Second-model scope review before publish | The reviewer reads the attacker-authored diff inside the same box; at a realistic base rate four flags in five would be false. |
| 20 | Native credential masking with Claude Code's built-in sandbox | Infeasible here: bubblewrap cannot start under the container's default seccomp profile without weakening the outer boundary. |
| 21 | Install-time supply-chain defaults | Folded into idea 1 as agent-runtime npm defaults; the pip/uv and scanner parts are moot for this image. |
| 22 | Pre-run policy-liveness probe as a standalone idea | Merged into idea 2 as the contract probe; three of its four checks turned out to cost no tokens. |

## Session Log

- 2026-10-01: Initial ideation — 61 raw ideas from six ideation frames, merged into 29 candidates, attacked by four critics (pragmatism, technical feasibility, security realism, evals/cost methodology); 7 survived. Platform facts verified against the installed CLI, the pinned binary and official docs; two external landscape surveys informed the candidates, a deliberate departure from the workflow's no-external-research default because the focus asked for the state of the art.
- 2026-10-05: Survivors reviewed with the owner; idea 1 (Seal the image) selected and handed to ce-brainstorm.
