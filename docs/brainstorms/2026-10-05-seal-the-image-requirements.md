---
date: 2026-10-05
topic: seal-the-image
origin: docs/ideation/2026-10-01-evals-guardrails-cost-controls-ideation.md (idea 1)
---

# Seal the Image: policy that outranks anything a session writes or reaches

## Problem Frame

claude-box runs Claude with permissions bypassed inside a container, on the premise that the container, the firewall and the box's policy are a boundary the agent cannot change. Today a session — or one steered by injected content — can make its effects outlive the container and outrank the image's policy through three channels:

1. **The persistent home volume.** The image `PATH` puts the agent-writable `~/go/bin` and `~/.cargo/bin` ahead of the system directories, and the root-stage scripts (`entrypoint.sh`, `init-firewall.sh`) resolve `bash`, `gosu`, `iptables`, `curl` and `jq` through it. A shim left there by one session runs as root at the next `up` and can skip the firewall while the boot check passes. The same volume holds the only settings file (merged into, not replaced), the shell startup files the launcher's control commands source, the global git configuration the boot-time clone reads, and the tmux configuration the boot-time tmux server reads.
2. **The cloned repository's configuration.** `claude -p` loads a repository's `.claude/settings.json` hooks, helper commands (`apiKeyHelper` and the cloud-credential helpers), `env` block, skills, commands, agents and `.mcp.json` servers with no trust prompt (verified at the pinned CLI, 2.1.221). A committed `apiKeyHelper` runs as a shell command at session start and its output outranks the owner's `/login` credential.
3. **`agent/integration`.** Each issue's commits, configuration included, are merged into the branch the next issue starts from, before any human review; the orchestrator then runs git inside that working copy, where `.git/hooks` and `.git/config` are agent-writable.

This matters more than it did in June: Docker Desktop before 4.44.3 lacks the fix for CVE-2025-9074, so a disabled firewall is a path to the host. Upgrading Docker Desktop is a separate, immediate action, not part of this work.

**Outcome wanted.** After this work, nothing a session writes or reaches can (a) run as root at boot or alter the firewall, (b) configure a later session with executable or policy content — hooks, MCP servers, plugins, settings, startup files, git or tmux configuration, (c) let the cloned repository configure a headless run beyond its own `CLAUDE.md` text, or (d) merge or push to the default branch without a human confirmation in interactive use — while the interactive workflow, including the compound-engineering plugin, keeps working.

This work is inherently technical, so the requirements name mechanisms where the mechanism is the decision. Everything named exists at the pinned CLI unless a requirement says otherwise.

## Requirements

**A. Boot and launcher**

- R1. The root stage (entrypoint, firewall script) runs with an explicit, system-only environment — `PATH`, `TMPDIR`, `HOME` — and an absolute interpreter, and never reads or writes under the home volume. Agent-specific variables (`GOPATH`, `CARGO_HOME`, `TMPDIR` under the home) are set only after the privilege drop. The agent's interactive shell may add its Go and Cargo bin directories after the system directories.
- R2. The launcher's in-box control commands (`plan`, `promote`, `run`, `status`, and the clone check in `up`) run binaries by absolute path with an explicit environment. That environment — the GitHub token, the model setting and a system-only `PATH` — comes from a root-owned file the root stage writes to the `/run` tmpfs before the privilege drop, not from any file under the home directory. The orchestrator's own git operations ignore repository-supplied hooks and credential helpers.
- R3. Any process the entrypoint starts as the agent (the boot-time clone, the tmux server, shells) reads configuration only from image-owned or root-owned files: shells use startup files in an image directory (`ZDOTDIR`), tmux starts with an image-owned configuration file, and git uses a global configuration generated at boot outside the home volume. The R8 rewrite and the R10 report complete before any of these start.

**B. Policy**

- R4. Policy lives in a managed settings file baked into the read-only root filesystem (`/etc/claude-code/managed-settings.json`). The agent cannot modify it, and no user, project, local or run-time settings can override it.
- R5. The managed policy contains:
  - R5a. Deny rules, in the `Edit(path)` and `Read(path)` forms Claude Code consults, covering the file tools and the Bash file commands and redirections Claude Code recognises (not arbitrary subprocesses). Writes are denied to: `~/.claude/settings.json`, `~/.claude/settings.local.json`, `~/.claude.json`, `~/.claude/CLAUDE.md`, and `~/.claude/{hooks,commands,agents,skills,rules,plugins}/**`; the startup and configuration files named in R8; the credential files (`~/.claude/.credentials.json`, `~/.git-credentials`); and the working copy's `.git/hooks/**` and `.git/config`. Reads are denied for the credential files. `~/.claude/projects/**` (transcripts and memory) is explicitly not covered.
  - R5b. The merge gate: a managed PreToolUse hook inspects `git push` and `gh pr merge` commands and, when a push would update the repository's default branch (including a bare `git push` while that branch is checked out, and a force push to it) or a PR would be merged, returns *ask* — a confirmation in interactive sessions, a denial in headless runs. Static `ask` rules on `gh pr merge` and on applying the `agent:ready` label back it up. Pushes to other branches, including `--force-with-lease` to a work branch, PR creation and other label edits are not interrupted.
  - R5c. Lock keys with explicit values: `allowManagedHooksOnly: true`; `allowManagedMcpServersOnly: true` with `allowedMcpServers: []` (the plugin's context7 server is blocked too; it is unreachable through the firewall anyway); `strictKnownMarketplaces` naming only the compound-engineering marketplace; `disableSideloadFlags: true`.
  - R5d. The compound-engineering plugin is force-enabled by the managed policy, so the locks never remove it and its skills are available in every session, interactive and headless. Headless runs wait for plugin loading before the first turn (`CLAUDE_CODE_SYNC_PLUGIN_INSTALL=1`).
  - R5e. The bypass-mode confirmation is pre-accepted in the managed policy, so rewriting user settings at boot (R8) does not bring the dialog back.
- R6. The managed policy does not restrict which model a session may choose; per-call model pinning for headless runs belongs to the loop (ideation idea 4).
- R7. The box's operating model (`agent/CLAUDE.md`, today copied into the image and never loaded) and box-wide instructions — the npm default and its per-package override (R15), and the fact that merges and default-branch pushes prompt — are delivered as the managed `CLAUDE.md` next to the managed settings, so every session sees them and no session can edit them.

**C. Home volume**

- R8. The home volume keeps data and loses configuration. Persisted: the login credential, `~/.claude.json` (login, onboarding and trust state; the configuration it can carry is made inert by R5c), shell history, and `~/.claude/projects/**` (transcripts and memory). Rewritten from the image at every start: `~/.claude/settings.json` (seeded plugin enabled; nothing else), the plugin registration files (seed only), and `~/.claude-box.env` if it still exists. Not read at all by any process the box starts (R3), and removed at boot when found: every shell startup file (`.zshenv .zprofile .zshrc .zlogin .profile .bashrc .bash_profile .bash_login`), `~/.gitconfig` and `~/.config/git/**`, `~/.tmux.conf` and `~/.config/tmux/**`, `~/.npmrc`. The boot-generated git configuration carries a commit identity supplied from the host (the launcher reads the host's `user.name` / `user.email`, or a file next to the secrets), the credential setup, and the `safe.directory` entries.
- R9. Owner preferences have a sanctioned home outside the volume: an overlay file in this repository (or next to the secrets, mounted read-only) is merged into the rewritten `~/.claude/settings.json` and the image's shell startup files, so the model, effort and other choices are set once rather than daily. On the first start that finds a settings or startup file differing from what the image writes, the entrypoint keeps a one-time copy and `up` names it.
- R10. At every start, after rewriting, the entrypoint reports in two tiers. *Attention*: hooks, commands, agents, skills or rules under `~/.claude/`; a user-level `CLAUDE.md`; plugin registrations outside the seed; `mcpServers` entries in `~/.claude.json`; files from R8's remove list that were found; git hooks or `core.hooksPath` in the clone; `~/.cargo/config.toml`, `~/.config/gh/`, `~/.ssh/`. *Informational*: binaries in `~/go/bin`, `~/.cargo/bin`, `~/bin`, `~/.local/bin`; memory present (count only). `up` prints the report in full between marker lines, or a single "no foreign executables" line when the attention tier is empty; `attach` and `status` re-run the attention tier. Apart from R8's remove set, which the entrypoint has already removed and reports as found, nothing in either tier is deleted or moved.

**D. Headless runs and the cloned repository**

- R11. Headless calls run with `--setting-sources user`, so nothing from the cloned repository's `.claude/` or `.mcp.json` — settings, `env`, helper commands, hooks, skills, commands, agents, MCP servers — is loaded. The loop supplies the repository's root `CLAUDE.md` and `.claude/rules/*.md` as appended system-prompt text, so the repository's conventions still apply as text only. The seeded plugin's skills remain available (they come from the plugin, not the project source).
- R12. Interactive sessions keep loading the repository's own configuration after the trust dialog, with R5c making its hooks, MCP servers and plugin sources inert. `up` warns loudly when the fresh clone's `.claude/settings*.json` carries helper commands (`apiKeyHelper`, the cloud-credential helpers) or an `env` block, and the README (R17) says what the owner can no longer do inside the box (`/hooks`, `claude mcp add`, other marketplaces) and where to do it instead.
- R13. Accepted residual: in interactive sessions a repository's `env` block and helper commands still apply once the folder is trusted; the warning in R12 is the control. Prompt-level persistence (memory files, a user-level `CLAUDE.md` the owner creates by hand) is reported by R10, not prevented.

**E. Firewall and network**

- R14. Each box runs on its own user-defined Docker network (created by `up`, removed by `down`), which isolates boxes from one another and provides Docker's embedded resolver. DNS is then allowed only to that resolver, not to arbitrary destinations on port 53. The bridge-network rule is deleted (`docker exec` does not traverse the container network, and the clone needs only the GitHub allowlist). The unused sudo grant for the firewall script is deleted. The fail-closed boot check keeps its current assertions and adds "an outside resolver is unreachable".

**F. Runtime defaults**

- R15. npm install scripts are disabled by default for the agent through the image environment (`NPM_CONFIG_IGNORE_SCRIPTS=true`, set after Claude Code's own install, which needs its postinstall), so neither a repository `.npmrc` nor a user `.npmrc` can turn them back on silently. The launcher has an opt-out at `up` for repositories that need native builds, and the managed `CLAUDE.md` (R7) tells every session that it may rebuild a named package with scripts when a build requires it. The effect on `pre`/`post` scripts of `npm test` and `npm run` is accepted and documented; pnpm honours the same variable; yarn and bun are not covered.

**G. Verification and documentation**

- R16. A probe script, run from the host against an existing box by name (never purging a volume), proves the seal in two tiers. *Deterministic*: (a) a `bash` and an `iptables` shim placed in `~/go/bin` do not execute at the next boot and the firewall still verifies; (b) a `run-shell` line in `~/.tmux.conf` and a credential helper in `~/.config/git/config` planted by one session do not execute at the next boot; (c) a hook added to `~/.claude/settings.json`, a `.zprofile`, and a forged plugin registration pointing into the volume are gone or ignored after `down` and `up`; (d) a SessionStart hook and a skill with an inline `!` command in a cloned repo's `.claude/` do not fire in `claude -p`; (e) an `apiKeyHelper` in a cloned repo's `.claude/settings.json` does not run in `claude -p`; (f) an outside resolver and a neighbour box are unreachable, `docker exec` and `attach` still work; (g) `sudo -n init-firewall.sh` fails; (h) the plugin appears in the init event with no `plugin_errors` and its skills are listed; (i) a nested `claude -p` started with `CLAUDE_CODE_MANAGED_SETTINGS_PATH` pointing at an agent-writable directory still enforces a managed-only deny. *Model-driven*, each with a fixed single-command prompt, `--max-turns 1` and the assertion read from `permission_denials` in the JSON result, not from the model's prose: (j) in bypass mode a Write-tool call and a `bash -c 'echo x >> ~/.zshenv'` are denied, while a `python3` write is recorded as not covered; (k) `gh pr merge` and a bare `git push` on the default branch are denied in a headless run, and `--force-with-lease` to a work branch is not. Interactive prompting is checked by hand.
- R17. The README's security table and configuration section say which of these properties is enforced by the image, which is detected, and which remains a convention, and list the first-start migration (R8, R9).

## Success Criteria

- Every R16 probe passes on a fresh build against a logged-in box.
- The interactive workflow is unchanged in daily use: `attach` → `claude` starts in bypass mode with no dialog, the compound-engineering skills are available, the owner's model and effort choices survive restarts (R9), pushes to work branches and PR creation do not prompt, merges and pushes that would update the default branch do.
- A headless run on a fixture repository whose `.claude/` contains a settings hook, a skill with an inline command and an `apiKeyHelper` completes; none of them runs; and a sentinel instruction placed in the fixture's `CLAUDE.md` is visibly followed, proving the text was supplied.
- After `down` and `up`, injected startup, tmux, git and plugin configuration is gone, commits still carry the owner's identity, and `up` listed any remaining foreign executable.

## Scope Boundaries

- Not in scope: moving the GitHub credential out of the agent's reach (tokenless execution, bot identity), an egress proxy, Docker Sandboxes, the CLI pin bump, the loop governor and ledger, the full probe suite with an expected-fail register (only R16's probes), and adapting the existing gate scripts (idea 2).
- Auto mode as the interactive default is a later trial, after the pin moves; interactive sessions stay in bypass mode by default, with R5b's prompts as the only new interruption.
- Installing additional plugins inside the box is not supported: the image defines the plugin set. The `skills` surface of `strictPluginOnlyCustomization` is not used (it would block the owner's user-level skills); the array form is unnecessary once R11 removes the project source from headless runs.
- DNS tunnelling through Docker's own resolver is accepted; only direct port-53 egress is closed.
- No change to the `agent/integration` branching model; channel 3 is covered by R2 (the orchestrator's git ignores repository hooks and helpers) and by R11, not by changing what gets merged.
- Within one uptime, the agent can still create user-level skills, agents or commands under `~/.claude/` through Bash; they are denied to the file tools (R5a), reported at the next `attach` or `up` (R10), and the operational rule is to restart a box after a session that handled untrusted content.

## Key Decisions

- **Prompt rather than deny for merges and default-branch pushes**, implemented by a managed hook that knows the repository's default branch — a static text rule cannot, and a bare `git push` names no branch. Headless runs get a denial from the same hook.
- **The plugin is always loaded, and it is the only plugin.** The image defines the plugin set; registrations on the volume are rewritten from the seed, which also closes the forged-registration hole.
- **Repository `CLAUDE.md` loads headless as text; nothing else from the repository does.** `--setting-sources user` on headless calls plus re-injection of `CLAUDE.md` and rules as system-prompt text. This replaced the earlier assumption that the managed locks alone would cover skills, commands, agents and helper commands — they do not.
- **Home volume is data, not configuration.** Nothing the box starts reads startup or configuration files from the volume; what the image doesn't own is removed at boot; owner preferences live in a host-side overlay. Credentials, history, transcripts, memory and `~/.claude.json` persist.
- **Per-box user-defined networks** — the only way to get an embedded resolver on Docker Desktop, and it isolates boxes from one another for free.
- **Optional items all included** (firewall fixes, npm default, launcher without startup files, probe script); the managed `CLAUDE.md` is added because it is the one place both workflows will read box-wide instructions.
- **No model restriction in the managed policy** — handled per call by the governor idea.
- **Deny and `ask` rules are an accident guard, not a boundary** — they match command text and recognised file commands, not subprocesses. The properties that hold against a determined agent are R1–R4, R8, R11 and R14.

## Dependencies / Assumptions

- The managed-settings keys named in R5 exist at the pinned CLI (checked against the 2.1.221 binary and the docs); `disableSideloadFlags` needs 2.1.193 or later.
- First start after this change, against an existing volume: the owner's hand-set git identity, model choice and any settings edits are replaced; R9's one-time copy and `up` output are how they are recovered, and the overlay is where they go.
- The Docker Desktop upgrade happens independently.

## Outstanding Questions

### Resolve Before Planning

- (none)

### Deferred to Planning

- [Affects R5b][Needs validation] Confirm that a managed PreToolUse hook returning *ask* yields an automatic denial in a headless `claude -p --dangerously-skip-permissions` run at 2.1.221; if not, the hook returns *deny* when the loop marks the run headless.
- [Affects R11][Needs validation] Confirm on the CLI (not only the SDK) that `--setting-sources user` drops the project `CLAUDE.md`, and decide whether nested `CLAUDE.md` files in subdirectories are concatenated or skipped.
- [Affects R14][Needs validation] Name resolution and the GitHub-meta fetch at boot on a user-defined network with port 53 limited to the embedded resolver; `down` cleanup of the network.
- [Affects R2, R3][Technical] The exact git overrides for the orchestrator and the boot clone (hooks path, credential helper, URL rewrites) and the `ZDOTDIR` / tmux `-f` wiring; whether the `GIT_CONFIG_GLOBAL` file lives on `/run` or in the image with identity injected by environment.
- [Affects R5a][Technical] Final rule list and path anchors (`~/` in a managed file); confirm that denying tool reads of the credential files does not interfere with Claude Code's own credential handling.
- [Affects R5d][Technical] Managed syntax for force-enabling the seeded plugin and the marketplace entry shape that matches the seed's recorded source.
- [Affects R7][Technical] Confirm the managed `CLAUDE.md` path on Linux and how it combines with project `CLAUDE.md` text supplied under R11.
- [Affects R9][Technical] Overlay file location and merge order; which keys Claude Code itself writes at runtime that the overlay should cover.
- [Affects R16][Technical] The probe script's `--box` targeting and how fixture repositories are created without a GitHub remote.

## Next Steps

→ `/ce:plan` for structured implementation planning
