# Deepening log — "Seal the image" plan

Companion to [`2026-10-05-001-feat-seal-the-image-plan.md`](2026-10-05-001-feat-seal-the-image-plan.md). The plan itself carries only the corrected text and the Research Insights an implementer needs; this file records **what changed between the first draft and the deepened plan, and why**, so the history does not clutter the plan.

## How the deepening was done

1. **Find.** 41 agents read the first draft (555 lines): 5 skill appliers, 12 per-section researchers, 24 reviewers. They returned 467 raw findings. Seven reviewers (Rails, Python, TypeScript, frontend races, two design reviewers, schema drift) reported "not applicable".
2. **Verify.** No finding went into the plan unchecked. 19 were judged one by one by two skeptics each (18 kept, 1 refuted) in a first pass; the other 448 were then merged and re-checked per plan area by 22 independent verifiers, each told to refute what it could against the repo, the official docs and the pinned Claude Code 2.1.221 binary. Result: 240 distinct verified items — 47 must-fix (the first draft stated something false, contradicted itself, or would have left the implementer blocked), 134 additions, 59 minor — and 67 dropped (10 refuted, 23 duplicates, 14 generic, 11 out of scope, 9 already in the plan).
3. **Reconcile.** Where verified items disagreed with each other the author decided (new decision rows D26–D32, corrections to D1–D25) and re-tested one disputed point on the pinned binary (how invalid settings are reported).
4. **Edit.** After merging duplicates across areas, 191 items were applied by 25 editors, one per disjoint range of the plan; must-fix corrections were made in place.
5. **Review.** The author read the whole result, settled the cross-section points the editors flagged (last section of this file) and moved the per-section "corrections" lists here.

Identifiers such as `K4` or `R190` below are internal finding ids kept for traceability (`K0`–`K17`: the 18 findings double-checked in the first pass; `R…`: raw findings).

Limits: the Docker daemon was down throughout, so nothing was run in a container. Everything that needs a running box is listed in the plan's Phase 8.

## Findings that were refuted

- **Whole-object settings diff and agent-stage merge instead of PREF_KEYS subtraction** — Design alternative, not a defect: an unknown preference key yields the same single MIGRATED line under both rules, so risk row :488 does not 'go away'; it also moves the overlay merge to the agent stage, contradicting K5 and the root-stage republish kept under R190/R071.
- **Flat migrated directory instead of stamps** — Not the same recovery path: with a flat dir and `mv -f`, a later boot that finds a session-recreated ~/.zshrc overwrites the owner's original migrated copy - the one file the copy exists to preserve. Stamps are what prevent that; design preference otherwise.
- **Drop boot-time hook self-test and managed-file re-assertions** — Design preference, not an error: the boot run exercises runtime-only inputs (/run/claude-box/env and default_branch, uid 1000 under env -i, ~/.tmp on the volume) that do not exist at build; cost fits the NFR. D23 stands.
- **Use --output-format json for the loop instead of stream-json** — Plan line 216 chooses stream-json deliberately for a live channel; the hook's deny reason exists only in the stream's tool_result (see the permission_denials item), so the loop needs the stream.
- **Print attention tier from .zshrc instead of the attach gate** — `tmux attach` to an existing session starts no shell, so .zshrc never prints at attach; /tmp/claude-box/attention would be agent-written and agent-writable; conflicts with K2 (live cb-report in attach/status).
- **Keep /run tmpfs at Docker's default mode** — Design preference, not a defect: mode=0755 is what the plan ('agent cannot create or replace entries') relies on, costs nothing, and the plan already carries the 1777 fallback; bin/claude-box:132 confirms only that the line exists.
- **Agent forging report blocks via /proc/1/fd/1** — Mechanism does not hold: the container starts as root, so its stdio pipes are root-owned 0600 and re-opening /proc/1/fd/1 as uid 1000 after the gosu drop gives EACCES (moby/moby#31243, https://github.com/moby/moby/issues/31243); tmux daemonises onto /dev/null so no agent process inherits fd 1. K2 already moves attach/status off the log; the R122 item's extractor takes the first block before boot-complete anyway.
- **Drop network labels and orphan handling** — The label is what lets up/down refuse to touch a same-named network claude-box did not create the plan 'never removes an unlabelled network'); removing by name alone loses that guard.
- **URL-scoped credential helper survives the env reset** — Tested on git 2.47: a `credential.https://github.com.helper` planted in .git/config did not fire under the plan's `credential.helper=` (empty) + override env pair; scoped and unscoped keys feed one helper list and the empty value clears it. No plan change needed.
- **Claude Code's Bash shell snapshot honours `ZDOTDIR`** — refuted by two skeptics on the pinned binary: the snapshot's rc resolver joins the file name to `os.homedir()`; the `ZDOTDIR` lookup the finding quoted belongs to the `claude install` alias-cleanup code. The plan's statement (the snapshot sources `$HOME/.zshrc` if it exists) stands.

## Findings left out as out of scope

- **Move ~/.claude/{CLAUDE.md,rules,skills,...} at boot with an overlay slot** — Origin R10 ('nothing in either tier is deleted or moved'), R13 ('user-level CLAUDE.md ... reported by R10, not prevented') and Scope Boundaries (user-level skills stay; reported at next attach/up) decide this explicitly; plan D21 follows them.
- **Verification matrix for every acceptance criterion** — Adds ~8 new test scripts the origin never asked for; its R1 PID-1 row (root /proc/1/environ with PATH/HOME) contradicts K1; the host/daemon split is already stated at the plan.
- **Inventory repo skills/commands/agents in the headless context** — Origin R11 and Key Decisions: 'Repository CLAUDE.md loads headless as text; nothing else from the repository does' — pointing the model at repo skills/commands as instructions widens that decision.
- **Wall-clock timeout around claude -p and the test command** — Pre-existing unbounded loop (loop.sh:167,179); origin has no run-time bound requirement and the loop governor is deferred the plan. The no-result case is handled in the pipeline item.
- **Add allowManagedPermissionRulesOnly to the managed file** — Key exists at the pin, but its only stated benefit is for the future auto-mode trial (origin line 78 excludes it); effect on user-file writes and defaultMode was not verified, and it would silently void overlay permission rules (R9 owner config).
- **Deny Edit on the clone's .claude/settings*.json** — Origin R5a fixes the path list and R12/R13 accept this residual with the boot warning as the control; the rule would also block legitimate repo edits to tracked files, and Bash writes bypass it anyway.
- **Post-deploy monitoring table for the loop and status** — Adds loop stop conditions, init.json and denial counters the origin never asked for; live `status` reporting is already covered by K2, and the dialog tripwire is deterministic (R382).
- **Add yarn/pnpm/bun user rc files to the migrate set** — Origin R8 enumerates the remove set (`~/.npmrc` only) and R15 says yarn and bun are not covered; the finder itself rates it not a scripts hole and low urgency.
- **rustup proxies with RUN-scoped CARGO_HOME; RUSTUP_AUTO_INSTALL=0** — Confirms the plan's CARGO_HOME/RUSTUP_HOME split (no change). RUSTUP_AUTO_INSTALL exists (rustup docs, default 1) but a non-stable rust-toolchain.toml failing slowly is pre-existing behaviour unrelated to the seal; origin does not ask for it.
- **Node 20 base image EOL, bump to node:22** — A base-image bump is not asked for by origin R1-R17; the seal does not depend on it.
- **Plan lacks the superpowers writing-plans header** — Format rule of a different skill; the plan is a ce-plan document and the origin asks for no such header. Its 'Global Constraints' facts are already in the plan (lines 296, 109, 475) or covered by K8 (uuidgen).

## Corrections by section

Headings are the plan's section names. Each bullet is a change made in place in that section, with the evidence in a clause.

### Problem Statement

- Sudoers reference narrowed from `Dockerfile:69-79` to `:77-79`: `:70-72` (`useradd`, directories, `chown`) and `:74-76` (`COPY` + `chmod 0755` of the two root scripts) stay; only the `&& echo … && chmod 0440` tail is the grant. The other line references in this section were re-read against the working tree (`Dockerfile:118`, `docker/entrypoint.sh:30-38`, `:49-66`, `:72-101`, `:116-117`, `:196`, `docker/init-firewall.sh:117-118`, `:120-123`, `bin/claude-box:214,226,236,259,273`, `orchestrator/loop.sh:51`) and hold.

### Proposed Solution

- Precedence line: the first draft had managed > user > project. The documented stack is managed > command line > project local > project shared > user, so a trusted clone's settings files outrank the boot-rewritten user file in interactive sessions; bypass survives there because the `.zshrc` alias is a command-line flag (D13).
- Owner fragments: `zshrc`/`tmux.conf`/`gitconfig` were shown as sourced by the image files straight from `/run/secrets/owner/`. The agent uid has no `CAP_DAC_OVERRIDE` and `secrets/` files are 0600 (`docker/entrypoint.sh:8-11`), so the root stage republishes them under `/run/claude-box/owner/` — see D24 and Phase 1.
- `gh/config.yml` moved from `/run/claude-box/gh/` to the image (`/etc/claude-box/gh/config.yml`); it is a constant and the rootfs is read-only.
- `/run/claude-box/gitconfig` no longer lists a credential helper: an empty `helper =` in the global file resets the `/etc/gitconfig` entry, so the helper has one definition there — see Phase 1.
- Added the scripts and files the first draft folded into others: `cb-agent-stage` (D26), `cb-report` (D28), `cb-headless` (D29), `/run/claude-box/default-branch` (D30); managed files have one source under `agent/` (no `docker/managed/`).

### Decisions made during planning

- D1: "static `ask` rules do not fire under `bypassPermissions`" was wrong — they prompt under bypass and are denied in `-p` (settings reference, `permissions.ask`); a hook `ask` is already a denial in `-p` at the pin (binary read); the fallback reason addressed a human although only the model reads a `deny` reason; the Phase 8 trigger is a bare `git push`, since `gh pr merge` is caught by the static rule regardless of the hook.
- D2: `paths:`-scoped rules are inlined (scoping not evaluated), `.claude/CLAUDE.md` is included, symlinks are excluded for every candidate, budgets are per file / whole section, and the header no longer lets repository text "override" — the first draft and the prototype disagreed on each.
- D3: the upstream `--dport 53` rule applies only to bare `<ip>` ExtServers entries (Engine < 28); `host(<ip>)` entries (Engine ≥ 28) need none, so the R14 amendment is conditional. The `127.0.0.11` rules stay port-less (`docker/init-firewall.sh:115-116`).
- D4: `safe.directory` IS carried in the generated global file (origin R8); the credential helper has one definition in `/etc/gitconfig` (an empty `helper =` in the global file reset it, making the system entry dead code); the override block gained `core.excludesFile`, `core.attributesFile`, `core.askPass`, `commit.gpgsign`, `GIT_TERMINAL_PROMPT=0` and is set per call; the `.git/config` rewrite runs before every `cgit()` call and is stated as best-effort.
- D5, D7: "verified" → "read from the 2.1.221 code; confirm in Phase 8" (the research digest records both as not executed). D5 keeps the home-level `.claude.json` rule; D7 no longer claims a managed block "in the system prompt, above the project text" — CLAUDE.md tiers arrive as a system-reminder in the first user message.
- D6: `enabledPlugins` stays in the user template as well as the managed file; `extraKnownMarketplaces` is dropped, not moved.
- D8: jq operand order (carried left, declared right — `*` lets the right operand win); the policy diff is one-directional; stamps are lazy and the oldest is never pruned; the inline key list is replaced by the single `PREF_KEYS` definition in Phase 3.
- D9: no `--repo` argument; (d), (e), (h), (i) are deterministic; `subtype`/`is_error` are not a pass/fail gate; a third refusal guard for unsaved work; the probe no longer prunes stamps it did not create.
- D10: the OAuth-wins rule is stated (`docker/entrypoint.sh:74-88`); the first draft's "exports it (`CLAUDE_CODE_OAUTH_TOKEN` / `ANTHROPIC_API_KEY`)" allowed exporting both.
- D12: both callers go through `cb-headless` (D29); the plugin-install wait is bounded.
- D13: template spelled out in full, `skipDangerousModePermissionPrompt` made managed-only, the `claude` alias kept, precedence stated as managed > command line > project > user — a user-level `defaultMode` alone is outranked by a project one; the flag is not (today's `docker/entrypoint.sh:104-110`).
- D16: lookup is per key, overlay first, with `--includes` — `git config --global` does not follow `[include]` once a file scope is selected, and the overlay fragment is what wins inside the box.
- D17: "nothing cheaper detects it deterministically" was wrong — the `--plugin-dir` refusal is decided from the managed scope only (`function t2t(){return Lr("policySettings")?.disableSideloadFlags===!0}` in the 2.1.221 strings) before any credential check, so probes `l1`/`l3` and a build `RUN` prove liveness logged out. The old "k1 = `gh pr merge` denied by the hook" was neither the right id (frozen table: `k3`) nor a hook proof (the static `ask` rule denies it in `-p`); `k2` is the hook proof.
- D18: one warning in `cmd_build` instead of two (`up --latest` calls `cmd_build --latest`, `bin/claude-box:120`); the list gained the version-gated changes checked against the changelog (see tripwires).
- D20: marked superseded by D28 — origin R10 says `attach` and `status` *re-run* the attention tier; a log replay cannot see in-uptime writes. Enter gate only on a TTY (`read` at EOF under `set -e` would kill `attach`).
- D23: the three events now live in `merge-gate-test.sh --quick`; a dangling `origin/HEAD` symref makes one event depend on the `origin/HEAD` path (a bare `git init` only ever exercised the fallback); "within 2 s or fail the boot" became "wrong decision fails, latency warns". The discriminating event must be *gated via `origin/HEAD`* — with D30's union, `git push origin main` is gated either way and discriminates nothing.
- D24: fragments are republished by the root stage — `docker/entrypoint.sh:11` records that reading `/run/secrets/*` needs `DAC_OVERRIDE`, which the agent does not have; the gitconfig fragment is validated because it becomes global config for the control path.
- D25: no `--label claude-box.schema=2` on `docker run` (containers inherit image labels); `status` displays instead of dying; the "old launcher + new image" case is attributed to the firewall precondition, not the label.
- D26–D32 are new rows from the deepen review; other sections cite them by id.

### Boot sequence

- Entrypoint split (D26): the drop line execs `cb-exec /bin/bash /usr/local/bin/cb-agent-stage`; the first draft re-entered `entrypoint.sh --agent-stage` through an inline `bash -c 'set -a; …'`. The `keepalive|shell|<cmd>` dispatch (`docker/entrypoint.sh:165-182`) and the image `CMD` go away — no script in the repo passes a CMD.
- Agent-stage `umask 022` → `umask 077`: today's value (`docker/entrypoint.sh:24`), inherited by the tmux server, shells, Claude's Bash tool and the loop; nothing needed the change. `umask 022` belongs only to the root stage's `/run/claude-box/*` writes, which must be agent-readable.
- `CLAUDE_BOX_WORKDIR` "from the launcher env" → derived by the root stage from `CLAUDE_BOX_REPO` together with `CLAUDE_BOX_ORIGIN_URL` (K4): the launcher passes only `-e CLAUDE_BOX_REPO` (`bin/claude-box:137`) and `env -i` drops it, so nothing else could feed the env file.
- "keep-alive (as today)" → `exec /usr/bin/env -i /bin/sleep infinity` plus a logged `root env:` line (K1): after the drop PID 1 is uid 1000 and would carry the whole env file (`GH_TOKEN`) in `/proc/1/environ`; the root environment can only be proven from the log.
- `/run/claude-box/gh/` removed from the `install -d` and write lists: the gh config is constant in the image (`GH_CONFIG_DIR=/etc/claude-box/gh`). `/run/claude-box/owner/` added: `/run/secrets/*` needs `DAC_OVERRIDE` (`docker/entrypoint.sh:11`), which the agent does not have, so the fragments are republished by root (D24).
- `TERM=…` → `TERM="${TERM:-xterm-256color}"`: `up` runs `docker run -d` with no TTY (`bin/claude-box:125`), so root has no `TERM` and a bare `$TERM` under `set -u` would abort the boot.
- `/run` tmpfs gains `size=64m` (replaces `bin/claude-box:132`, keeps today's cap); the `--label claude-box.schema=2` run argument is dropped (containers inherit image labels, D25).
- Steps renumbered 0–11: new step 0 (guards + plugin pre-scan before the wipe destroys the evidence); REMOVE gains `~/.config/git/credentials` (it would otherwise be moved into the stamp with `~/.config/git/`); MIGRATE is enumerated and gains the bash startup files and `~/.netrc`; pruning keeps the oldest stamp + newest 4 (the first-boot stamp is the only copy of the owner's pre-seal files).
- Step 4: "copy+MIGRATED if a policy key differs" → one-directional diff (D8); the symmetric form printed a MIGRATED line on a fresh volume.
- Step 6: self-test is `merge-gate-test.sh --quick`; a wrong decision fails the boot, a slow one only warns (the 2 s boot-failing limit contradicted the 5 s worst-case NFR).
- Steps 7/9/11: blocks are named (`report`, `repo-config`), produced by `cb-report` (D28), and marker lines are printed bare — `log()` prefixes `[entrypoint] ` (`docker/entrypoint.sh:18`) and would break whole-line matching.
- Step 10: the `'exec /usr/bin/zsh -l'` argument is dropped; `exit-empty off` in the image config keeps the sealed server alive after the last shell.

### Process configuration map

- "agent shells" row split in two: Claude's Bash tool never reads the image `.zshrc` — the 2.1.221 snapshot is `execFile(shell, ["-c","-l", script])` (login, non-interactive) and its rc path is `homedir()/.zshrc`, not `ZDOTDIR` (strings dump). Details and consequences: Phase 1 `.zshrc` bullet.
- `.zshenv` "sources `/run/claude-box/env`" → once per process tree behind the `CLAUDE_BOX_ENV` sentinel (D27); re-sourcing in every zsh reset `PATH`/`TMPDIR` in each tool call.
- Snapshot residual reworded: the snapshot is taken once per session, so a mid-uptime `~/.zshrc` reaches *later* sessions of the same uptime (including the loop's next issue), and it is listed live by `cb-report --attention`, not only at the next boot (see R13).
- Startup-file list completed to the eight files of origin R8 and the deny list (bash files were missing).
- Owner fragments: `/run/secrets/owner/{zshrc,tmux.conf,gitconfig}` → `/run/claude-box/owner/…` — the agent has no capabilities and `docker/entrypoint.sh:11` records that even root needs `DAC_OVERRIDE` for these mounts, so the `[ -r ]` / `source-file -q` guards would have skipped them silently (D24; see Phase 1 root stage).
- gh: `GH_CONFIG_DIR=/run/claude-box/gh` → `/etc/claude-box/gh` (constant file, shipped in the image).
- git: credential helper has one definition (`/etc/gitconfig`); the generated global file carries identity and `safe.directory` only. Control-path row no longer claims includes are never read — the `.git/config` rewrite is best-effort (D4).
- tmux: `-f` binds only the process that starts the server → `exit-empty off` and `attach` via `new-session -A` with `-f` added; `~/.config/tmux/tmux.conf` added to the never-read list (it is in the default search list `-f` replaces).
- npm row covers pnpm: pnpm ≥ 11 ignores `NPM_CONFIG_IGNORE_SCRIPTS`; both variables are exported (see Phase 1 env file).
- Root-stage row names its env inputs: `EXTRA_ALLOWED_DOMAINS` (`docker/init-firewall.sh:41-45`) is kept, `CLAUDE_BOX_SKIP_FIREWALL` is deleted (D26).

### Managed policy

- Heading: source is `agent/managed-settings.json` and the draft is cited at its in-repo prototype path; "validated" now refers to the draft, because the block below differs from it (absolute anchors, exec-form hook, new keys).
- `deny`: added `Edit(//home/agent/.claude.json)` next to the `CLAUDE_CONFIG_DIR` path — origin R5a names the home-level file, and a nested `claude` started with `env -i` falls back to `$HOME/.claude.json`.
- `ask`: two label rules → one. `*` compiles to `.*` in the 2.1.221 Bash matcher (`Vhe`: `replaceAll("*",".*")`, anchored), so `… --add-label agent:ready*` was a strict subset of `… --add-label *agent:ready*`.
- Added `"disableClaudeAiConnectors": true` — the key exists in the 2.1.221 schema and is honoured from any settings source; without it a `/login` box fetches the account's connectors at every start and prints a policy warning.
- Hook `args`: `["-p", "/opt/claude-box/hooks/merge-gate.sh"]` — user-settings `env` reaches hook processes at the pin, and `bash -p` ignores `BASH_ENV`.
- Notes: `cp`/`mv`/`cd`-compound coverage narrowed (`vUy`/`EUy` return an ask for flagged `cp`/`mv` and for `cd`-compounds before the per-path deny loop; bypass turns that ask into allow); static ask rules stated as live under bypass (K3); string-form fallback removed (`CLAUDE_CODE_SHELL_PREFIX` is applied only on the non-exec branch of the hook spawn).

### Merge-gate hook contract

- Prototype reference: draft v1 `merge-gate.sh` + `matrix.sh` → in-repo `merge-gate.v2.sh` + `matrix.v2.sh` + `matrix-additions.sh` (v1 has no timeout, no overrides and swallows git failures with `|| ref=""`).
- "a hostile `.git/config` cannot stall the hook into its fail-open timeout" was false: re-run on the host, `[include] path = <mkfifo>` stalls `git symbolic-ref` with both overrides and `GIT_OPTIONAL_LOCKS=0` present (killed by `alarm 3`, rc 142). The timeout is now the bound and a timeout is itself a gating decision; `timeout 5` → `timeout -k 1 2` (5 sequential 5 s calls exceeded the 15 s hook timeout).
- Default branch: "`origin/HEAD`, fallback set only when absent" → always-on union with the root-owned boot name (D30). `git remote set-head origin work/x` made `git push origin main` pass on v1 and on v2 without a boot name.
- gh recognition list completed from the prototype (`gh pr|issue edit|create --label/-l`, `gh api` merge and ref patterns); "~25 commands" → 76 + 28 rows (`grep -c '^run '`).
- One reason text "<what> — <how to do it as a human>" → two texts: `ask` is shown to the user only, `deny` to Claude only (hooks reference, `permissionDecisionReason`).
- Documented miss "`cd sub && git push` resolving the branch from the hook's `cwd`" removed: v2 follows `cd` and escalates an unresolvable one. The nested-`claude -p` miss now says the resulting `ask` is still a denial in `-p` at the pin.
- Input bullet: hook started with `bash -p`, `GIT_*` scrubbed — verified on the host: `BASH_ENV=<exit 0 script> /bin/bash hook` never reaches the body, `/bin/bash -p` does.

### Headless call shape

- Inline `claude | tee | jq` block → the `cb-headless` contract (D29); the probe uses the same script, so a drift in either caller cannot go unprobed (`--dry-run` is only `MODE=dry-run` inside the planning prompt, bin/claude-box:200-229).
- `--session-id "$(/usr/bin/uuidgen …)"` removed: the Dockerfile installs no `uuid-runtime` (Dockerfile:24-35, :49-51) and nothing consumes the id.
- `permission_denials[] (command + reason)` → `{tool_name, tool_use_id, tool_input}`: the 2.1.221 schema is `E.object({tool_name:E.string(),tool_use_id:E.string(),tool_input:E.record(…)})` (strings.txt). The reason is the `tool_result` for the same `tool_use_id`.
- Unguarded pipeline → `PIPESTATUS[0]` written to `<out>/exit`, `</dev/null`, stderr to its own file: `claude -p` exits non-zero on every `is_error` result and `loop.sh:16` runs `set -euo pipefail`; the binary carries `Warning: no stdin data received in 3s` (strings.txt).
- `select(.type=="result")` → `jq -cR 'fromjson? | select(…)'`: a killed run leaves a truncated last line.
- `CLAUDE_CODE_SYNC_PLUGIN_INSTALL_TIMEOUT_MS=60000` added: without it the pinned code does `await Pr` with no bound (`if(Yt>0){…Promise.race…}else await Pr`), before the first query, out of reach of `--max-turns`/`--max-budget-usd`.
- `cb-build-context` comment: budgets are 40 000 bytes per file and 60 000 for the whole repository section (prototype `PER_FILE_MAX`/`TOTAL_MAX`, one counter), not 40 000 + 60 000; `.claude/CLAUDE.md` is included; the regular-file rule covers the root `CLAUDE.md` too (the prototype's `[[ -f ]]` follows symlinks); header wording no longer says the repository text overrides.
- `MAX_BUDGET` → `--budget` (the loop's variable is `MAX_BUDGET_USD`, orchestrator/loop.sh:20).
- "missing/partial file is a hard CLI error" → missing is a hard error (`Append system prompt file not found`); an empty file is accepted, so `-s` is the only guard.

### Network

- Step 2: an upstream rule is added only for bare `<ip>` entries; `host(<ip>)` gets none — moby sets `HostLoopback: !rc.md.NSOverride` from v28.0 (v27.3.1 only for loopback/zoned/v6 addresses) and dials `HostLoopback` upstreams from the daemon namespace (K0).
- Step 2: "or from the original `resolv.conf` Docker records" removed — the `# ExtServers:` comment is the only source inside the container; WARN narrowed to bare IPv6 entries.
- Step 1: grep anchored — the first-draft pattern also matched `nameserver 127.0.0.111` (prototype fixture `network/y.conf`); die message now names the matching launcher, the only detection of old launcher + new image (D25).
- Step 3: "host /24" is the container's default-gateway /24 (`init-firewall.sh:100-104`), not Desktop's `192.168.65.0/24`; its derivation goes with the rule.
- Step 3: IPv6 block must assert its result — every call at `:137-145` ends in `2>/dev/null || true` and the verify block tests nothing over IPv6, while Desktop ≥ 4.42 defaults new networks to dual-stack.
- Step 3: `ALLOWED_DOMAINS` listed only `api.anthropic.com`; the 2.1.221 binary also calls `https://platform.claude.com/v1/oauth/token` and `https://claude.ai/oauth/claude-code-client-metadata` (K12).
- Step 4: negative `dig` extended to every `host()` upstream — on Engine ≥ 28 that is the proof that `127.0.0.11` is the only port-53 path.
- Step 5: the sudoers grant is `Dockerfile:77-79`; `:70-72` create the agent user and `:74-76` copy and chmod the two root scripts.

### Phase 0 — Preflight

- Implementation Phases intro: "Phases 1–3 land as one change set" → Phases 1–5 (D31). After Phases 1–3 alone the committed launcher (`bin/claude-box:124-145`, no `--network`, no identity env) cannot boot the new image, and no `cb-plan`/`cb-build-context` source exists for Phase 1's `COPY` (current `Dockerfile:74-100`). Checks are split Host / Box because the daemon is down until Phase 8.
- Auth bullet: "run `claude auth status --help` … to fix the exact flags" → settled. Re-run on the pinned binary, logged out: exit 1 and `{"loggedIn": false, "authMethod": "none", "apiProvider": "firstParty"}`.
- `PREF_KEYS` bullet: derivation by grepping four names → cross-check of the Phase 3 list. The 2.1.221 writers are enumerable (32 static `xi("userSettings",{key:` sites, 14 `ZD("key"` calls, the 16-key `tMt` copy from `.claude.json`); the digest list misses 18 of them. Location `docker/entrypoint.sh` → `docker/agent-stage.sh` (D26).
- "Check: none" → real checks; the prototypes directory exists in the repo but is untracked (`git status`: `?? docs/plans/2026-10-05-001-seal-the-image-prototypes/`).

### Phase 1 — Image, root stage, firewall

- Files line: `docker/managed/` is gone. The managed sources are `agent/managed-settings.json` and `agent/CLAUDE.md` — one file, where the draft named two and left `Dockerfile:98` copying it to the never-loaded `/opt/claude-box/CLAUDE.md`. Added `docker/agent-stage.sh` (D26), `cb-report` (D28), `cb-headless` (D29), `assert-image.sh` and the constant `docker/etc/gh/config.yml`.
- Sudoers reference `:69-79` → `:77-79`: `Dockerfile:70-72` create the agent user and `:74-76` install the two root scripts; both stay.
- `ENV`: `:111-115` contained `GOTOOLCHAIN=local` (`:112`), which stays. `AGENT_USER`, `CLAUDE_CONFIG_DIR` and `CLAUDE_CODE_PLUGIN_SEED_DIR` leave the image `ENV` as well, so a bare `docker exec … env` shows no `/home/agent` variable (probe `x1`).
- `PNPM_CONFIG_IGNORE_SCRIPTS=true` added next to the npm variable: pnpm 11.28.4 and 12.9.1 ignore `NPM_CONFIG_IGNORE_SCRIPTS` and run the project's `prepare`; pnpm 10.34.6 does the reverse.
- `COPY` list: `--chmod=` added (plain `COPY` keeps the checkout's mode bits). `merge-gate-test.sh` was run by the build but never copied. `cb-plan`/`cb-build-context` were copied before their sources exist — resolved by D31 (one change set, first build after Phase 5), not by moving the `COPY` lines.
- `ENTRYPOINT`/`CMD` bullet added: D26 deletes the `keepalive|shell|<cmd>` dispatch that `CMD ["keepalive"]` (`:126`) fed.
- `! grep -rq 'claude-box.env' …` could never pass: the regex `.` matches the `/` in `/run/claude-box/env` (`cb-exec`, `.zshenv`). Now a fixed string with the leading dot.
- `grep -q '^#!/bin/bash' f1 f2` passed when any line of either file matched; now line 1 of each file. All repo scripts start `#!/usr/bin/env bash` today.
- `jq -e .` on the managed file → whole-shape comparison: at the pin an unknown or mistyped key and a string-valued lock (`"true"`) are ignored without any warning.
- Hook entry asserted in exec form with `-p`: `CLAUDE_CODE_SHELL_PREFIX` wraps shell-form hook commands only (2.1.221 hook spawn code), and `-p` skips `BASH_ENV`.
- Seed check widened from the plugin id to the marketplace `source` object: the allowlist match compares `repo`, `ref` and `path` exactly, so a `ref` on one side silently blocks the plugin.
- Sentinel: the assertion greps the managed codeword `SEAL-MANAGED-OK` (probe `s1`).
- Owner `zshrc`/`tmux.conf`/`gitconfig` are no longer read from `/run/secrets/owner/` by agent processes; the root stage republishes them under `/run/claude-box/owner/` — secrets are `chmod 600` host files on a bind mount that even root needs `DAC_OVERRIDE` to read (`docker/entrypoint.sh:11`, `secrets/README.md`), so `[ -r ]` / `source-file -q` would have skipped them silently (D24).
- Env-file key list completed: `env -i` drops the image `ENV`, and the first draft restored only two of its values (`Dockerfile:15,85,106-115`) — interactive `claude` would have run with the auto-updater and non-essential traffic on, `go` without `GOTOOLCHAIN=local`. `CLAUDE_BOX_REPO`/`ORIGIN_URL`/`WORKDIR` had no writer (`bin/claude-box:137` passes only `CLAUDE_BOX_REPO`); the root stage now derives them.
- `GIT_AUTHOR_*`/`GIT_COMMITTER_*` removed from the env file: environment identity outranks `[user]`, which defeated the fragment-last ordering.
- Generated gitconfig carries no `[credential]` keys and gains `[safe] directory`: an empty `helper =` in the global file resets the `/etc/gitconfig` entry (git 2.47, `git credential fill`), so "belt-and-braces" was dead code.
- Owner gitconfig fragment is validated before it is appended: one bad line would break every git call, the boot clone included.
- `gh/config.yml` is an image constant, not a boot-time write; `GH_CONFIG_DIR=/etc/claude-box/gh`.
- The overlay WARN on `permissions.defaultMode` is gone (it reported the sanctioned auto-mode switch as a problem at every boot, D13); D10's OAuth-before-API-key rule is spelled out (`entrypoint.sh:74-88`).
- Root stage: EXIT trap added (`set -e` exits without printing `BOOT FAILED`); `CLAUDE_BOX_SKIP_FIREWALL` branch deleted; drop line reuses `cb-exec` and targets `cb-agent-stage` (D26).
- `.zshenv` loads the env file once per process tree (D27); `.zshrc` sets `HISTFILE` + `INC_APPEND_HISTORY` (Debian's `/etc/zsh/zshrc` sets none); alias source reference corrected to `entrypoint.sh:104-110`.
- `tmux.conf`: "current defaults" was wrong (no tmux config exists in the repo); the file is new and sets `exit-empty off`.
- Firewall allowlist gains `platform.claude.com` and `claude.ai`: the pinned binary's token and client-metadata URLs are on those hosts; only `api.anthropic.com` was listed (`docker/init-firewall.sh:25-40`).
- Check split into Host / Box (D31).

### Phase 2 — Managed policy content

- Files: `docker/managed/{managed-settings.json,CLAUDE.md}` → `agent/managed-settings.json` and `agent/CLAUDE.md` as the single source (the first draft named two sources for `/etc/claude-code/CLAUDE.md` and never removed `Dockerfile:98`).
- Validation: "no invalid-settings warning in `--output-format json` init" could never fail — 2.1.221 prints rule warnings in text mode only (`H!=="json"&&H!=="stream-json"` gate in the binary), prints nothing for unknown keys, string-valued locks or a non-JSON file, and reads `disableSideloadFlags` from `policySettings` only (`function t2t(){return Lr("policySettings")?.disableSideloadFlags===!0}`), so `--settings` plus `--plugin-dir` on the host yields `Not logged in`, not a refusal. Replaced by the four checks; re-run here logged out on the pinned binary: text-mode `-p` with `--settings` → stdout `Not logged in · Please run /login`, stderr empty, rc 1.
- Stall fixture: `core.fsmonitor=/bin/sleep 30` → FIFO `include.path`. `symbolic-ref`/`config --get`/`rev-parse` never spawn fsmonitor, so the old fixture passed trivially; a FIFO include blocks every git command even with the `GIT_CONFIG_COUNT` overrides. "A decision within 5 s" now means a gating decision.
- Check "green on the host": a stock macOS host has no `/usr/bin/timeout` (nor `timeout`/`gtimeout` on `PATH`); the host run uses the shim and the image build is authoritative. Check split Host / Box per D31.
- User template: `enabledPlugins` stays (origin R8; D6/D13); `extraKnownMarketplaces` is dropped, not "moved to the managed file" (the managed JSON has no such key); the committed template never carried `skipDangerousModePermissionPrompt`.
- First-boot list: was `defaultMode`, `skipDangerousModePermissionPrompt`, `extraKnownMarketplaces`, `model`. `defaultMode` is identical in old and new file, `model` is a carried preference (D8), and `skipDangerousModePermissionPrompt` is on the volume only when the bypass dialog was accepted (the binary writes it to `userSettings` on accept). Added the box-written files every old volume carries (`docker/entrypoint.sh:97-102`, `:107-110`, `:115`).
- Managed `CLAUDE.md`: npm stated as a default (`up --allow-install-scripts` makes a literal `=true` false); pnpm recipe corrected; "call it by path" scoped to headless runs (D27); rc files are moved aside, not rewritten; the sentinel line is now defined.

### Phase 3 — Agent stage and home volume

- Agent stage is its own file `docker/agent-stage.sh` → `/usr/local/bin/cb-agent-stage` (D26); the old span is `entrypoint.sh:20-183`, not `:21-170` (the `if` at `:23` closes at `:183`).
- Step numbering 0–11 with the plugin pre-scan first: the first draft scanned at step 7, after steps 2 and 5 had already deleted and rewritten the records, so "plugin registrations outside the seed" (origin R10) could never be reported.
- jq operand order swapped (carried left, declared right): `*` lets the right operand win, so the first draft let carried preferences override the overlay.
- Policy diff is one-directional: the symmetric form differed on a fresh volume (`{}` vs the template) and printed a `MIGRATED` line on every first boot.
- `existing` needs the regular-file/object guard: `echo null | jq 'with_entries(.)'` exits 5 (host, jq 1.7.1), which under `set -e` was `BOOT FAILED` on every boot until `down --purge`.
- "copy `existing` to the stamp dir" → move: `cp` dereferences, the same bullet list already said never `cp`.
- `umask 077` kept (today's value, `entrypoint.sh:24`); the boot diagram's `022` is the root stage's.
- REMOVE set gains `~/.config/git/credentials`, MIGRATE set gains `~/.netrc`; "prune to the last 5" → oldest + newest 4, stamps created lazily, every `MIGRATED` line names the stamp path.
- Report and R12 scan are `cb-report --boot` / `cb-report --repo` (D28) instead of inline entrypoint code; the R12 key list gains `hooks`, `model`, `permissions.defaultMode`, `permissions.disableBypassPermissionsMode`.
- Delete list: line ranges corrected against the file; the alias at `:104-110` moves to the image `.zshrc` instead of disappearing; the entry-mode dispatch, `CLAUDE_BOX_STAGE` and `AGENT_USER` are named.
- Check split into Host / Box (D31); token grep scoped (transcripts, history and download caches excluded); the old-volume case names how the volume is produced.

### Phase 4 — Launcher

- Schema label: `--label claude-box.schema=2` on `docker run` removed — containers inherit image labels (moby `daemon/commit.go` `merge()`), so a container-side label could only mask an old image; `status` displays, `down` never checks (D25).
- `attach`/`status`: log replay replaced by a live `cb-report --attention` (D28, origin R10 "re-run"); `_report_block` is left for `up` and the stopped-box fallback.
- `/run` tmpfs: "add" → **replace** `bin/claude-box:132`, keeping `size=64m` (two entries for one path, or a lost cap, otherwise).
- Credentials: "empty file is valid" kept, but an empty file is no longer mounted (`-s` instead of `-r`, D10).
- Call sites: five `zsh -lc` → all 13 in-box calls (`sh -c` ×4, `sh -lc` at `:283`, bare `git`/`tmux`/`zsh`, relative `cb-ensure-labels`).
- Owner overlay: the host-readability check proves nothing about uid 1000 in the box; the root stage republishes the fragments (D24, Phase 1).
- Boot wait: exit semantics defined — `BOOT FAILED` or exit-without-marker = 1, still booting at 120 s = 0 (K16).
- `--allow-install-scripts`: one `-e` → three, so the container config env matches the env file and pnpm ≥ 11 is covered.

### Phase 5 — Orchestrator and headless calls

- Known-good template gained `remote.origin.fetch` and the four `core` keys: without the refspec `git fetch origin` moves only `FETCH_HEAD` and every `origin/*` ref the loop reads goes stale (reproduced on git 2.47: `origin/main` stayed one commit behind `ls-remote`).
- The rewrite moved from four hand-listed points into `cgit()`/`cgh()` (D4): the old list omitted `fetch`, `ls-remote` and `rev-list`, and `loop.sh:47` ran git before any rewrite (a FIFO `include.path` kills `git rev-parse` at a 3 s alarm, rc 142).
- The override block is per call, not exported: `claude -p` and `$TEST_CMD` are children of the loop and would inherit `core.hooksPath=/dev/null` and `commit.gpgsign=false` for the agent's own git.
- `gh` is wrapped too: with gh 2.94.0 every repo-scoped call (`repo view`, `issue list/view/edit`, `pr list`) spawns `git remote -v` + `git config --get-regexp '^remote\..*\.gh-resolved$'` in the working copy; `GH_REPO` or an explicit repo argument removes that, except for `gh pr create`, which runs git regardless.
- The inline `claude | tee | jq` at `:164` became a `cb-headless` call (D29) judged by the result file: on the pinned binary, logged out, `PIPESTATUS` is `1 0 0` with a complete result object, so under `set -euo pipefail` the old shape would abort the whole run and leave the issue `agent:claimed`.
- "first denied command + reason" now joins the stream: a `permission_denials[]` entry is exactly `{tool_name, tool_use_id, tool_input}` at 2.1.221 (schema in the strings dump); the reason is the `is_error` `tool_result` with the same id.
- `cb-plan` lost its `--output-format text` variant (one call shape, D29); the claude block is `loop.sh:159-169`, not `:164`.
- Default branch: "documented divergence" replaced by one root-written file read by loop and hook (D30).
- Check: stubs are cited from the repo prototypes; the simulation now uses a stream-json stub, a path-based `insteadOf`, `cgit credential fill` and a FIFO include — the earlier fixture passed vacuously (plain-text stub → empty `result.json`; no helper is consulted and no `https://` rewrite matches for a local remote).

### Phase 6 — Probe and test scripts

- (d), (e), (h), (i) moved from the model tier to the det tier — origin R16 lists them as deterministic, and a logged-out `claude -p` at 2.1.221 still emits the `system`/`init` event and runs project hooks / `apiKeyHelper` before ending `Not logged in`.
- "`/proc/1/environ` shows no secret" → `a3` (root-env log line + empty environ): after the drop PID 1 is the agent-side keep-alive, so only an `env -i` keep-alive makes the assertion true (K1).
- Markers moved from `/tmp` to `~/.cb-probe/marks/`, emptied right before `down`, so the oracle no longer depends on `/tmp` being recreated.
- `--repo` dropped: the value is read from the `claude-box.repo` label before `down`.
- "startup/git/tmux files gone (REMOVED lines present)" → `r1`: those files are MIGRATED, only the remove set prints REMOVED; each plant is asserted by its exact line.
- "`attach --quiet` works" → `f5`: `attach` ends in `docker exec -it` and cannot run from a script.
- "`dig @127.0.0.11` works" gained `f2`: `host()` upstreams get no rule and must be unreachable (K0).
- "`env` of a `docker exec -u agent`" → `x1` through `cb-exec`: a bare exec shows only the image `ENV`.
- "through `cb-plan --dry-run`'s call shape" → `cb-headless` (D29): `--dry-run` is only a mode word in the planning prompt.
- "empty `plugin_errors` and `mcp_servers == []`" → `h2`/`h4`: the key is omitted when empty, and `--strict-mcp-config` empties the list by construction.
- `j1` "denial recorded" → file absent + tool_result text (K10); "every probe checks `subtype`/`is_error` first" → the classification bullet (`error_max_turns` is the normal end of a one-turn tool attempt; an auth failure is `subtype:"success"`).
- (k) renumbered to the frozen ids; the hook proof is `k2`, not `gh pr merge` (the static ask rule also denies it headless).
- Output gained `SKIP` and `INCONCLUSIVE`; "prunes migrated stamps" → cleanup limited to the probe's own plants.

### Phase 7 — Documentation

- Files list: the `docs/` tmux guide never existed — `git show --stat 94ad952` touches `README.md` only and `docs/` holds brainstorms, ideation, plans; the recipe is at `README.md:145-153` and `:336`.
- `/tmp is noexec` statements are kept, not removed: dockerd seeds every `--tmpfs` with `noexec,nosuid,nodev` and `bin/claude-box:131-132` passes no `exec`; commit 6a97a1d moved `TMPDIR`/`GOTMPDIR` for exactly this reason.
- Security table: `enforced / detected / convention` became a Status column plus a Proof column, because the old check ("maps to a probe id") had no cell to hold the id; the four layer rows the first draft dropped (`README.md:320,322,324,325`) are kept.
- "Unavailable" list: `claude mcp add` is refused, not inert (`Cannot add MCP server "${e}": not allowed by enterprise policy` in the 2.1.221 strings), and `/hooks` writes nothing — it is a read-only viewer at the pin (`This menu is read-only`).
- `CLAUDE_BOX_MODEL`: `README.md:294` is the Configuration row, not Models (`:300-312`); `:338` carries the same claim. "Interactive uses the overlay/`/model`" was incomplete — with the variable unset, headless runs read the same `model` key, and the overlay beats an in-session `/model` at the next boot (D8).
- First-boot list: was `defaultMode`, `skipDangerousModePermissionPrompt`, `extraKnownMarketplaces`, `model`; the committed `agent/settings.json` has `permissions.defaultMode`, `extraKnownMarketplaces`, `enabledPlugins`, of which only `extraKnownMarketplaces` leaves the template (D6/D13), and `model` is a carried preference.
- Stamp pruning: "5-stamp pruning" → oldest + newest 4 (D8); the oldest stamp is the only copy of the owner's pre-seal files.
- `secrets/README.md`: overlay fragments are read by the root stage only (D24), so the first draft's implied "agent reads `owner/zshrc`" and any `chmod 644` advice do not apply.
- Check: split Host/Box (D31) and made a grep for `probe:<id>` (D32).

### Phase 8 — Box validation

- Hook-`ask` item now tests a bare `git push`, not `gh pr merge`: static `ask` rules prompt under `bypassPermissions` (settings reference, `permissions.ask`), so `gh pr merge` proves the static rule and could never trigger the D1 fallback.
- `/login` item no longer says the OAuth hosts "are in the allowlist": `docker/init-firewall.sh:25-40` lists only `api.anthropic.com`; the pinned binary also calls `platform.claude.com/v1/oauth/token` and `claude.ai/oauth/claude-code-client-metadata` (strings dump). All three resolve to one address today, which is why it works by coincidence.
- ExtServers item names both forms: `host(<ip>)` (Engine ≥ 28, forwarded from the daemon namespace, no rule) and bare `<ip>` (Engine 27.x, rule required) — moby `resolvconf.go` v27.3.1 vs v28.0.0.
- `/run` item: gh reads `/etc/claude-box/gh`, nothing under `/run`; the `mode=1777` fallback is gone (`/tmp` and `/run` are already `noexec`; a sticky world-writable `/run` would let the agent create entries beside `/run/claude-box`).
- Plugin item: "`plugin_errors` empty" → absent; the init event omits `plugin_errors`/`plugin_warnings`/`mcp_server_errors` when empty, and `--strict-mcp-config` makes `mcp_servers == []` true by construction, so `h4` (non-strict) is the allowlist evidence. The allowlist filter drops the server silently (`w3e` in the strings dump), hence no fallback assertion.
- `claude auth status` item reduced to the `/login` case: exit 1 + `{"loggedIn": false}` / exit 0 are settled on the pinned binary.
- Result-object item narrowed: `permission_denials[]` entries are `{tool_name, tool_use_id, tool_input}` with no reason; a hook `deny` returns before `canUseTool`, so it is recorded via `onPermissionDenial` but emits no `system/permission_denied` event; file tools reject in input validation and are not recorded (strings dump).

### Interaction Graph

- Agent stage is `cb-agent-stage`, reached through `gosu` + `env -i` + `cb-exec`; the report and R12 steps are `cb-report --boot` / `--repo` (D26, D28).
- `attach` runs `cb-report --attention` live instead of replaying the log; `up` trusts the log only up to the first boot-complete line (PID 1 is uid 1000 after the drop, so the agent can append to it).
- The loop's `.git/config` rewrite is inside `cgit()` on every call, not at listed points; the headless call is `cb-headless` (D4, D29).
- The probe's refusal rule also covers unsaved work in the clone (`down` removes the anonymous `/workspace` volume, `bin/claude-box:134`, `:303`).

### Error & Failure Propagation

- Hook rows: "the hook bounds its own git calls so a hostile `.git/config` cannot time it out" was false — a FIFO `include.path` stalls every git command and cannot be overridden from the environment; the per-query timeout is the bound and it escalates. A timed-out command hook renders no decision (hooks.md §Timeouts), so the fail-open residual is now stated: default-branch `git push` only.
- Managed-file row: the bypass dialog is no longer "the only runtime symptom" — `disableSideloadFlags` is read from `policySettings` only (`t2t()` in the 2.1.221 strings dump), so the `--plugin-dir` refusal (`l1`) is a model-free liveness check.
- `mv`/firewall rows: `set -e` only exits; the `BOOT FAILED` line comes from an EXIT trap in both stages (`docker/entrypoint.sh` has no trap today).
- `is_error` row: at the pin an auth failure is `subtype:"success"` + `is_error:true` + `terminal_reason:"api_error"`, and every `--max-turns 1` run that attempts a tool ends `error_max_turns`; neither field is a verdict on its own.
- Clone row: with the workdir read from a label the old empty-path check never fires; an explicit clone check replaces it.
- Pin-bump row: uses frozen probe ids; the old "(j3)" reference is gone (`j3` is now the `bash -c` NOTE probe).
- New rows: owner gitconfig fragment skipped (D24); boot exceeding 120 s exits 0.

### State Lifecycle Risks

- Stamps: "bounded to 5" now means oldest + newest 4, created only when something is stored — a count-only prune deleted the first-boot migration, the only copy of the owner's files, after five later migrating boots.
- "never holds credential files" narrowed to the box's own files: `~/.config/git/credentials` (git-credential-store's second file, `git help credential-store` FILES) joins the remove set; a moved `~/.npmrc`/`~/.netrc` can carry a token.
- `/run/claude-box/*` list made explicit; `gh/config.yml` is no longer written there (constant in the image), `default-branch` and `owner/` are new.
- `.git/config`: "never a control-path call" replaced by best-effort wording — everything runs as uid 1000 and `eval "$TEST_CMD"` sits between the rewrite and the push (`orchestrator/loop.sh:176-185`).
- Network reuse now has a condition (this key's label, no attached container).

### API Surface Parity

- Headless parity is one script (`cb-headless`) for `cb-plan`, the loop and the probe; `cb-plan --dry-run` is only `MODE=dry-run` in the prompt (`bin/claude-box:221-227`) and cannot carry a probe prompt.
- Launcher parity covers every `docker exec` (today `sh -c` at `bin/claude-box:209`, `:217`, `:234`, `:257` and bare `tmux`/`zsh`/`git` at `:157`, `:185`, `:192`), not only the `zsh -lc` sites.

### Integration Test Scenarios

- Scenario 1: the committed template has three keys (`agent/settings.json`); under the one-directional diff only `extraKnownMarketplaces` (and `skipDangerousModePermissionPrompt` when Claude Code wrote it on dialog accept) is reported — `defaultMode` and `enabledPlugins` stay in the template, `model` is a carried preference. The box-written `~/.zshenv`/`~/.zshrc`/`~/.gitconfig` (`docker/entrypoint.sh:97-115`) were missing from the expected lines.
- Scenario 2: path-based `insteadOf`, explicit `cgit credential fill`, FIFO `include.path` and a stream-json stub replace checks that could not fail; `core.fsmonitor=/bin/sleep 30` is not a stall fixture (the hook's queries never spawn it). Stub path is the in-repo `loop-sim/`.
- Scenario 5: negative address is the D22 pick, not `8.8.8.8`.

### Functional Requirements

- R1: the `/proc/1/environ` clause asserted `PATH`/`HOME`/`TMPDIR` of a root process, but after the `gosu` exec PID 1 is the agent-uid keep-alive — the root environment is now proven by the root stage's `root env:` log line and PID 1's environ must be empty (`a3`, D26).
- R1/R2: environment oracles go through `cb-exec`; a bare `docker exec … /usr/bin/env` shows only the image `ENV` (Dockerfile:106-115 loses `GOPATH`/`CARGO_HOME`/`TMPDIR`/`GOTMPDIR` in Phase 1) and is the negative oracle (`x1`).
- R2: "no `zsh -lc`" passed while `sh -lc` (`bin/claude-box:283`), `sh -c` (`:209,217,234,257`) and bare programs (`:157,185,192`) remained; the grep below finds all ten wrapper lines in today's launcher. "A Claude credential" became "at most one" (D10: OAuth token wins, `docker/entrypoint.sh:74-88`).
- R3: `#{config_files}` is an equality check with `-t box` (no client is attached; tmux 3.3a lists only `-f` files there); identity is asserted with `git var GIT_AUTHOR_IDENT` because the env file no longer exports `GIT_AUTHOR_*`.
- R5a: a Write/Edit path deny never appears in `permission_denials` at 2.1.221 — `j1` uses file-absent plus the tool_result text; `j5` is the only probe of a `Read()` rule; home-level `.claude.json` rule added.
- R5b: `gh pr merge` is denied by the static `ask` rule even with a dead hook, so only `k2` (bare `git push`) proves the hook; "decides within 5 s" now means a gating decision (the stall fixture is a FIFO `include.path`; `core.fsmonitor` is never spawned by the hook's queries).
- R5c: `mcp_servers == []` under `--strict-mcp-config` holds by construction — replaced by `h4`, `l2`, `l4`; `/hooks` is a read-only viewer at the pin, so "`/hooks` effects are inert" was not a testable statement.
- R5d: `plugin_errors` is omitted when empty and skills are namespaced; `claude plugin disable` output and `plugin list` are not the oracle.
- R7: one "sentinel codeword" became two distinct codewords (`SEAL-MANAGED-OK` / `SEAL-REPO-OK`); `l3` is the credential-free check.
- R8: "no rc files … including under `~/.claude-box-migrated/`" contradicted boot step 3, which moves them there; the unqualified `grep -r <token>` would fail on transcripts that predate the seal.
- R9: owner fragments are checked as root-owned copies under `/run/claude-box/owner/` (uid 1000 has no capability to read 0600 bind-mounted `secrets/owner/*`; `docker/entrypoint.sh:11`, D24); "keeps the model" is qualified by the overlay and the `INFO overlay overrides in-session:` line; fresh-volume and non-object (`null`) cases added because the first-draft diff was symmetric and `with_entries` exits 5 on a non-object (D8); stamp rule is oldest + newest 4.
- R10: `attach`/`status` run `cb-report --attention` live instead of replaying the boot log (origin R10 "re-run the attention tier", D28); `*.sample` hooks must not make the tier non-empty.
- R11: `cb-plan --dry-run` cannot carry a probe prompt — the shared shape is `cb-headless` (D29); d/e moved to the det tier (a logged-out `claude -p` still emits the init event and would still run a project hook/`apiKeyHelper`), sentinel split into `s0`–`s3`.
- R12: one scanner (`cb-report --repo`) for boot and the loop; adds `permissions.defaultMode` / `permissions.disableBypassPermissionsMode` (the latter makes the alias's `--dangerously-skip-permissions` be rejected); `env` reported by variable name only because the output lands in `docker logs`.
- R14: "`dig @<each ExtServer>` … are the only port-53 paths" was wrong after K0 — `host(<ip>)` upstreams get no rule and must be unreachable; `--ipv6=false` and the `/login` hosts (`platform.claude.com`, `claude.ai`; only `api.anthropic.com` is in `docker/init-firewall.sh:25-40`) added.
- R15: a bare `docker exec … env` shows the container config, not the sealed environment — the oracle goes through `cb-exec`; `PNPM_CONFIG_IGNORE_SCRIPTS` added (pnpm ≥ 11 ignores the npm spelling); the opt-out is three `-e` flags so `docker inspect` and the env file agree.
- R16: "(a)–(k)" replaced by the frozen ids (D32); output states gain `SKIP`/`INCONCLUSIVE`; third refusal guard (unsaved work in the clone, which `down` destroys); `--tier det` no longer needs a login.
- R17: "no `/tmp noexec` claim" reversed — dockerd adds `noexec,nosuid,nodev` to every `--tmpfs` without `exec`, and `bin/claude-box:131-132` passes none; Proof column added so the README cross-check is a grep.

### Non-Functional Requirements

- Boot bound: "increase ≤ 3 s" had no baseline and no measurement (`docker/entrypoint.sh:18` `log()` prints no timestamps; a delta against the old image is unmeasurable once it is gone) → the new agent-stage steps are bounded directly through one `SECONDS` log line.
- Hook bound: "≤ 5 s worst case" dropped. The env overrides do not bound the hook — an `include.path` pointing at a FIFO stalls every git command (re-checked on the host: `git symbolic-ref` under `GIT_CONFIG_COUNT` overrides + `GIT_OPTIONAL_LOCKS=0` killed by a 3 s alarm, rc 142) — so the per-query timeout is the bound and it must itself produce the gating decision. One bound for one property: ≤ 2 s per query, 15 s hook timeout, self-test latency warns only.
- Secret line: `/proc/1/environ` added as an asserted-empty location, and the tmux server / agent shells named as carrying `GH_TOKEN` by design (K1: after the drop PID 1 is uid 1000; without `env -i` the keep-alive would inherit the whole env file, as `docker/entrypoint.sh:172` `exec sleep infinity` does today).

### Quality Gates

- Host gates added as their own line: the first draft had only build-time gates, which left Phases 1–5 unverifiable while the daemon is down (D31). The settings rewrite/policy diff is pure jq, so `docker/settings-rewrite-test.sh` catches the spurious-MIGRATED risk without a box (see Phase 3).
- Loop simulation: `critic-feas/sim/bin/` was outside the repo and there was nothing to "promote" into a driver — the stubs now live under the in-repo prototypes `loop-sim/` and `docker/loop-test.sh` is new code. The "or extends `plan-test.sh`" alternative is dropped (`plan-test.sh` needs a daemon).
- The imported stub `loop-sim/claude` prints plain text (`echo "done"`), so the D29 call shape would write an empty `result.json`; the gate now states the non-vacuous conditions (details in Phase 5).
- Probe gate: "green" → "no FAIL and no INCONCLUSIVE" (D9 output states; NOTE/TRIPWIRE/SKIP do not block).
- README cross-check: manual reading → grep for the `probe:<id>` tag (D32).

### Success Metrics

- "Zero persistence" → "Zero configuration drift": `<boot marker>` was defined nowhere; a start-of-boot marker is always older than the boot's own step 4/5 rewrites (non-empty result), an end-of-boot marker makes the check vacuous, and the sweep included paths R8/R10 keep on purpose (`.claude.json`, `history.jsonl`, `sessions/`, `backups/`, `plugins/data`).
- Probe metric: "100 % of non-tripwire probes" → "no FAIL and no INCONCLUSIVE" — the probe has six output states (D9) and exits non-zero on FAIL only, so INCONCLUSIVE must be checked from the output, not the exit status.
- Policy drift: precondition added — at 2.1.221 the first start in a config dir (interactive or `-p`) runs a one-time migration that writes `~/.claude/settings.json`.
- Loop observability: "100 % of headless runs leave a `result.json`" → runs that return a result; a crash or kill leaves none and is blocked explicitly. `permission_denials` holds Bash/hook denials only at the pin.

### Dependencies & Prerequisites

- Version list: "all keys verified" → "present in the pinned binary" (existence was checked in the strings dump; behaviour is confirmed in Phase 8); added `disableClaudeAiConnectors`, `--max-turns` and `CLAUDE_CODE_SYNC_PLUGIN_INSTALL_TIMEOUT_MS` (all present at 2.1.221; D29 and the managed file use them); the hook `args` entry no longer implies a string-form fallback.
- Docker: "any supported version" → the two engine generations — Engine < 28 forwards host-configured DNS upstreams from the container namespace (bare `<ip>`, rule needed), Engine ≥ 28 from the daemon namespace (`host(<ip>)`, no rule); Desktop ≥ 4.42 defaults new networks to dual-stack.
- Host: identity lookup order is overlay first, per key (D16); the host checks of D31 need `jq`/`shellcheck`; `/usr/bin/timeout` does not exist on macOS.

### Risk Analysis & Mitigation

- Hook-`ask` row: medium → low and re-scoped to the default-branch push — static `ask` rules prompt under `bypassPermissions`, so `gh pr merge` and the relabel are gated without the hook; the hook's `ask` is a forced decision in the 2.1.221 interactive handler (Phase 8 confirms with a bare `git push`).
- ExtServers row: mitigation now names both forms (`host(<ip>)` = no rule, bare `<ip>` = rule); an empty rule set is the normal state on Engine ≥ 28.
- `/run` row: `mode=1777` fallback removed (settled; nothing agent-owned lives under `/run`).
- Preference-allowlist row: impact is a line and a reset preference after each change of the key, not "each boot"; the list comes from the binary's writers; the README pointer now names the Troubleshooting row.
- Launcher/image row: the two directions are detected differently (D25) — the old launcher has no schema check.
- `plugin_errors` row: medium → low and the "errors mention only context7" fallback removed — the allowlist filter drops a blocked plugin MCP server silently at 2.1.221.
- Pin-bump row: extended from two items to the version-gated list of D18.
- Hook-stall row: `timeout 5` + overrides + `GIT_OPTIONAL_LOCKS=0` do not bound the hook — a FIFO `include.path` stalls every git command and `core.fsmonitor` is never run by the hook's queries; the bound is the per-query timeout, which escalates.
- First-boot row: "copies under the stamp dir" → moved, never copied.
- `stream-json` row: the loop decides from `result.json`; `claude -p` exits 1 on every `is_error` result and `loop.sh` runs under `set -euo pipefail` (`orchestrator/loop.sh:16`, `:167`).
- Rows added: dual-stack network default, seeded-plugin hooks under `allowManagedHooksOnly`, one-way first `up`.

### Resource Requirements

- Effort split "Phase 1–3 / Phase 4–5" → "Phases 1–5, one change set": Phase 1's `COPY` list installs files written in Phases 2 and 5, and the committed launcher (`bin/claude-box:124-145`: default bridge, no identity env) cannot boot the new image (D31).
- "copy the prototypes into the repo" removed and the out-of-repo prototype paths (`plan-research/…`, `critic-feas/sim/bin/*`) replaced: the files are in `docs/plans/2026-10-05-001-seal-the-image-prototypes/` since 2026-10-05.

### Future Considerations

- `claude-box doctor` bullet removed: `attach`/`status` already run the report-only live scan (`cb-report --attention`, D28), and the det tier needs a restart by design (its probes assert boot behaviour).
- Allowlist narrowing added as a future item, not scope: `docker/init-firewall.sh:76` adds GitHub's `.actions` ranges to the ipset and `:125` accepts any protocol/port to the set; the origin does not ask for narrowing and it may break Actions-hosted downloads.

### Documentation Plan

- "`docs/` tmux guide" removed: commit `94ad952` changed `README.md` only and `docs/` holds `brainstorms/`, `ideation/`, `plans/`; the recipe lives at `README.md:150` and `:336`.
- README bullet expanded from four sections to every section Phase 7 names; the npm section, the pin note and the `seal-probe.sh` usage were promised here and in R15's acceptance without a home heading.
- `secrets/README.md` bullet now names the three existing statements that become false (`:3`, `:6`, `:39-41`) and states that all `owner/` files are read by the root stage only (D24), not by the agent uid.

### Origin

- Amendments list rebuilt: R8 gains the `permissions.defaultMode` template key (D13); R10 is amended by D15 only (D20's log replay is superseded by D28); R14 applies only while Engine < 28 (`host(<ip>)` upstreams need no rule); R15 (pnpm) and R16 (`sudo` absent; model-tier oracles) added.

### Internal References

(each re-read in the working tree):
- Agent stage `:21-170` → `docker/entrypoint.sh:20-183` (`if` at `:23`, `fi` at `:183`; `:165-182` is the CMD dispatch).
- Alias writer is `:104-110`; `~/.zshenv` writer `:97-102`; `ANTHROPIC_MODEL` block `:92-95`.
- Sudoers grant `:69-79` → `Dockerfile:77-79` (`:70-72` create the user and directories, `:74-76` copy and chmod the two root scripts); `GOTOOLCHAIN=local` at `:112` stays.
- Secret mounts `:140-141` → `bin/claude-box:140-142` (`gh_token` is `:142`); credential check `:110-111` → `:110-112`; in-box call sites extended from the five `zsh -lc` lines to all thirteen.
- Loop call site `:164` → `orchestrator/loop.sh:159-169` (invocation at `:167`).
- Research digest line no longer cites an out-of-repo location as the home of the prototypes.

## Points the author settled after the section edits

The 25 editors worked in parallel on disjoint ranges and flagged where sections had to agree. These were decided once and applied everywhere:

- **Root-stage warnings reach `up` through a file.** The root stage appends its `WARN` lines to `/run/claude-box/warnings`; the agent stage replays them inside the report block (`up` prints marker blocks only).
- **"Root stage never touches the home" as a grep.** `entrypoint.sh` holds the literal `/home/agent` on exactly one line, the constant `AGENT_HOME=/home/agent`; the build asserts that.
- **Image `ENV` keeps `CLAUDE_CONFIG_DIR` and `CLAUDE_CODE_PLUGIN_SEED_DIR`** (an editor had removed them): a bare `docker exec … claude` then still finds the same config directory and seed. The negative environment oracle (`x1`) is "no `GOPATH`/`CARGO_HOME`/`TMPDIR`/`GOTMPDIR` and no `/home/agent` entry in `PATH`".
- **Workdir has one derivation.** The launcher computes it and passes both the label and `-e CLAUDE_BOX_WORKDIR`; the root stage validates and forwards it and derives only the origin URL and `GH_REPO`.
- **`GH_REPO` in the env file.** A host check showed every repo-scoped `gh` call runs `git remote -v` in the working copy, i.e. reads the agent-writable `.git/config`; with `GH_REPO` exported, `gh` never asks git which repository it is in.
- **Owner gitconfig fragment is included, not appended**: the generated global file ends with `[include] path = /run/claude-box/owner/gitconfig` (the validated root-stage copy), so `git config --show-origin` names the fragment.
- **Seed ↔ managed-policy equality is a build assertion only** — the image is immutable, so boot does not repeat it.
- **Self-test events** use names that cannot be real branches (`cb-selftest-default`, `cb-selftest/work`); with the default-branch union the discriminating event is a push to the dangling `origin/HEAD` target.
- **Test seams are inert in a box.** `MERGE_GATE_TIMEOUT_BIN`, `MERGE_GATE_FACTS_DIR` and `CB_CLAUDE_BIN` count only where the real thing is absent (`/usr/bin/timeout` missing; `/run/claude-box` not a directory).
- **`cb-headless` details**: `--no-persist`, stdout = the result text, exit = claude's status (also in `<out>/exit`), `--tools` forwarded even when empty.
- **Preference allowlist.** 41 keys verified in the 2.1.221 strings plus three forward-compatible ones. Deliberately not carried: the keys that route sessions off the box or change the permission flow, `teammateMode` (tmux teammates are separate `claude` processes that do not inherit `--setting-sources` before 2.1.281) and `cleanupPeriodDays` (it deletes transcripts — the audit trail). The last one is the author's own addition during review, not a verified finding; pinning it in the managed file is left as an owner decision.
- **`no foreign executables`** follows the origin: printed when the ATTENTION tier is empty; INFO lines may follow.
- **Probe details**: `c4` plants a symlinked `known_marketplaces.json` (a symlinked `settings.json` cannot share a boot with `c1`); `f6` reads the firewall's boot log instead of the ipset (no root exec in the probe); an accepted `claude mcp add` is a NOTE until Phase 8 confirms the refusal; the probe waits for the boot-complete marker itself because `up` exits 0 on a slow clone; a fourth refusal guard (five stamps already present).
- **`status` reads the branch from `.git/HEAD` with `head`**, not with git, so a planted `include.path` cannot stall it.
- **Managed `CLAUDE.md` size limit** is 6000 bytes (4 KB did not fit the content list).
- **Host-only gates**: `settings-rewrite-test.sh` and `firewall-parse-test.sh` run on the host, not as build steps; `merge-gate-test.sh` is the one test copied into the image (build run, boot `--quick`, probe `p1`).
- **Container-log trust.** One verifier wrote that an agent process can append to the container log because PID 1 is uid 1000; another showed that re-opening `/proc/1/fd/1` fails with `EACCES` (the pipe is root-owned 0600). The plan keeps the defensive rule (read nothing after the first boot-complete line) without claiming the attack works.
- **Grounding file preserved**, research digest not: `research/grounding.md` sits with the prototypes; the 300 KB digest was not kept because parts of it were superseded during deepening.
