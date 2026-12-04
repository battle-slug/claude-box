# claude-box

A hardened Docker sandbox for running **Claude Code fully autonomously**
(`--dangerously-skip-permissions`, subagents, plugins) on macOS / Docker Desktop — giving
Claude freedom *inside* a hardened boundary (see [known limits](#known-limits)):

- **Container** — non-root, read-only root filesystem, all Linux capabilities dropped, no
  Docker socket, CPU/memory/PID limits. Claude works on a fresh clone, never on your host
  files; the outer boundary is Docker Desktop's Linux VM.
- **Network** — default-deny egress allowlist for Anthropic, GitHub, and package registries
  (npm / PyPI / Go proxy / crates.io). It filters by IP address, and those registries sit
  on shared CDN addresses, so it narrows egress but is **not** an exfiltration barrier.
- **Credentials** — one Claude key + one GitHub token scoped to *your* repos, injected as
  runtime secrets (never baked into the image).

It works one GitHub repo at a time, uses that repo's **Issues** as its planning surface and
work queue, and saves work only by pushing branches and opening PRs — which **you** merge.

> **Unofficial.** claude-box is an independent project, not affiliated with or endorsed by
> Anthropic. Claude and Claude Code are trademarks of Anthropic.

---

## Contents
- [Prerequisites](#prerequisites)
- [Getting started](#getting-started) (credentials, GitHub token, build)
- [Workflow A — interactive (compound-engineering)](#workflow-a--interactive-compound-engineering)
  - [Working with tmux](#working-with-tmux) · [Running more sessions](#running-more-sessions--which-kind-do-you-need)
- [Workflow B — autonomous (issue queue)](#workflow-b--autonomous-issue-queue)
- [Command reference](#command-reference)
- [How it works](#how-it-works)
- [Language toolchains](#language-toolchains)
- [Keeping Claude Code current](#keeping-claude-code-current)
- [Configuration](#configuration)
- [Security model](#security-model)
- [Troubleshooting](#troubleshooting)
- [Verifying the build (test gates)](#verifying-the-build-test-gates)
- [Project layout](#project-layout)
- [License](#license)

---

## Prerequisites

- **macOS** with **Docker Desktop** running (arm64 / Apple Silicon supported).
- A **Claude subscription** (Pro/Max) *or* an **Anthropic API key**.
- A **GitHub fine-grained PAT** for the repos you want to work on (for cloning private
  repos, creating issues, pushing branches, and opening PRs).
- `npm` on the host is only needed if you use `build --latest` (to resolve the newest
  Claude Code version).

---

## Getting started

### 1. Provide a Claude credential

Pick **one** (see [`secrets/README.md`](secrets/README.md) for detail):

```bash
# Preferred: subscription (uses your Pro/Max allowance, not API credits)
claude setup-token                                  # run on a machine with a browser
printf '%s' 'sk-ant-oat...' > secrets/oauth_token   # paste the printed token

# OR: API billing
printf '%s' 'sk-ant-...'     > secrets/anthropic_key
chmod 600 secrets/*
```

**Or log in interactively** (uses your subscription plan): create an *empty*
`secrets/oauth_token` (`: > secrets/oauth_token`) and run `/login` once inside each box.
Keep the file empty — an injected token overrides `/login`. The login persists in that
box's `~/.claude` volume.

### 2. Provide a GitHub token

Create a **fine-grained PAT** at <https://github.com/settings/personal-access-tokens/new>:

- **Repository access → "Only select repositories"** → pick **all the repos** you'll use
  with claude-box (one token can cover many; you don't need one per repo). Or "All
  repositories" for maximum convenience.
- **Repository permissions:** **Contents**, **Issues**, **Pull requests** → *Read and
  write*. **Metadata** auto-selects to *Read* (required).
- Short expiry (e.g. 30 days); renew the same token when it lapses.

```bash
printf '%s' 'github_pat_...' > secrets/gh_token
chmod 600 secrets/gh_token
```

> Scope = blast radius: a token scoped to your selected repos means a leak only affects
> those repos. To keep separate tokens per repo, put each in its own folder and point the
> launcher at it: `CLAUDE_BOX_SECRETS=/path/to/secrets bin/claude-box up ...`.

### 3. Build the image

```bash
bin/claude-box build            # pinned, reproducible version
bin/claude-box build --latest   # newest Claude Code from npm
```

`up` builds automatically if no image exists, so you can also skip straight to a workflow.

---

## Workflow A — interactive (compound-engineering)

Drive Claude yourself inside the sandbox, using the `compound-engineering` plugin's stages.

```bash
bin/claude-box up you/your-repo        # hardened sandbox, fresh clone of the repo
bin/claude-box attach you/your-repo    # tmux session with a shell, already in the repo
```

`attach` lands you in a **shell** inside the cloned repo (not directly in Claude) — so you
can use `git`, run tests, etc. Start Claude from there:

```bash
claude
```

The box runs **unrestricted by default** — `bypassPermissions` is baked into the sandbox's
settings, so Claude (and any subagents it spawns) won't stop to ask for confirmation. The
container/firewall/scoped-token are the boundary, so the prompts add nothing inside. (A
`claude` shell alias also passes `--dangerously-skip-permissions` as a backstop.)

The plugin's stages are **skills** named `ce-*`: type `/ce` to filter to them
(`/ce-ideate`, `/ce-plan`, `/ce-work`, …). A typical flow:

1. `/ce-ideate` or `/ce-brainstorm` — explore the idea
2. `/ce-plan` — turn it into a plan (and optionally **create GitHub issues**)
3. `/ce-work` — implement; it runs the repo's tests (`go test`, `cargo test`, `npm test`)
   and commits once they pass

The agent can install deps, build, run, and **test** in-sandbox (see
[toolchains](#language-toolchains)).

> **First session in a fresh container:** if `/ce` shows nothing, `/exit` Claude and
> relaunch it — the very first session can race plugin registration (upstream quirk);
> `/plugin → Installed` will show `compound-engineering · enabled` either way.

### Working with tmux

`attach` connects you to a persistent **tmux** session named `box` inside the container.
The five things to know:

| You want to… | Do |
|---|---|
| **Step away, keep everything running** | **`Ctrl-b` then `d`** (detach). Claude keeps working; `attach` again anytime — even from a different terminal. |
| Open a **second window** in the same session | `Ctrl-b c` (new), `Ctrl-b n`/`p` (cycle), `Ctrl-b 0–9` (jump) — e.g. watch `git log` or run tests beside a working Claude. |
| Quit Claude but stay in the box | `/exit` (or `Ctrl-C` twice) → you're back at the shell. |
| Leave entirely | Detach (`Ctrl-b d`) — **don't** type `exit` in the last shell: that ends the tmux session (see below). The container keeps running either way. |
| Shut the sandbox down | `bin/claude-box down <repo>` from the host (add `--purge` to wipe the `~/.claude` volume too). **Push anything you want to keep first** — the repo clone is discarded. |

**If `attach` says `no sessions`:** the last shell in the session was `exit`-ed, which ends
the tmux session (the container and your `/workspace` files are untouched). Recreate it:

```bash
docker exec -it -u agent claude-box-<owner>-<repo> \
  tmux new-session -A -s box -c /workspace/<repo>
```

(`-A` = attach-or-create. Nothing is lost — same clone, same `~/.claude`.)

### Running more sessions — which kind do you need?

| Situation | What to use | Why |
|---|---|---|
| Another **pane/shell on the same work** (watch logs, run `git`/tests beside Claude) | tmux window: `Ctrl-b c`, or `bin/claude-box shell <repo>` from another terminal | Same container, same clone. Don't run two *Claudes* editing the same working tree — they'll fight over files and the git index. |
| A **second Claude working in parallel** on the same repo | Second container: `bin/claude-box up <repo> --name work2` → `attach work2` | Fully isolated: own fresh clone, own `~/.claude` volume, own resource limits. The two meet only via git push/PRs. Tear down with `down work2 --purge`. |
| A **different repo** | Just `up`/`attach` the other repo | One container per repo is the design; names never collide. |

Multi-container notes:
- **Host resources add up** — each box gets its own limits (default 6 GB / 3 CPUs). Stack
  several with smaller budgets: `CLAUDE_BOX_MEM=4g CLAUDE_BOX_CPUS=2 bin/claude-box up ...`.
- **Autonomous runs** (`claude-box run`) on the same repo from two containers are serialized
  by the repo lease — the second fails fast instead of duplicating PRs. Interactive
  sessions are unaffected by the lease.

---

## Workflow B — autonomous (issue queue)

Let Claude turn a goal into issues and work them into reviewable PRs, unattended.

```bash
# 1. Turn a goal into draft issues (explore --dry-run first if you like)
bin/claude-box plan you/your-repo "Add a dark-mode toggle persisted in localStorage" --dry-run
bin/claude-box plan you/your-repo "Add a dark-mode toggle persisted in localStorage"

# 2. Triage on GitHub, then admit the ones you want built (your gate)
bin/claude-box promote you/your-repo 12
bin/claude-box promote you/your-repo 13

# 3. Run the loop (gate on tests with --test-cmd; omit to skip the test gate)
bin/claude-box run you/your-repo --max-issues 5 --test-cmd "go test ./..."

# 4. Review & merge the PRs on GitHub (your second gate)
```

For each `agent:ready` issue the orchestrator: takes a repo lease → reconciles an
`agent/integration` branch off your default branch → branches `work/issue-<N>` → has Claude
implement it → runs `--test-cmd` (blocks the issue if it fails) → opens a **PR to your
default branch** → stacks the work onto `agent/integration` so dependents build on it →
closes the issue. Issues it can't finish get **`agent:blocked`** + a comment and the loop
continues. **It never merges to your default branch — that's always you.**

State lives in issue labels, so a crashed run resumes idempotently (no duplicate PRs).

---

## Command reference

```
bin/claude-box build [--no-cache] [--latest]
bin/claude-box up <repo> [--name N] [--build] [--latest]
bin/claude-box attach <repo|name>
bin/claude-box shell <repo|name>                 # one-off agent shell (non-tmux)
bin/claude-box plan <repo|name> "<goal>" [--dry-run]
bin/claude-box promote <repo|name> <issue#>      # agent:draft -> agent:ready
bin/claude-box run <repo|name> [--max-issues N] [--test-cmd CMD] [--dry-run] [--force-lease]
bin/claude-box status [<repo|name>]
bin/claude-box down <repo|name> [--purge]        # --purge also drops the home volume
bin/claude-box help
```

- `<repo>` is `owner/name` (cloned from GitHub) or a git URL.
- `<repo|name>` accepts either the repo spec or a `--name` you gave at `up`.
- One sandbox per repo, named `claude-box-<owner>-<repo>`.

---

## How it works

- **Clone-on-launch.** `up` clones the repo *fresh* into `/workspace` each time — the agent
  never sees your host files. Work is saved by pushing, not by writing to your Mac.
- **`agent/integration` branch.** A staging branch, reconciled off your default branch at
  the start of each run, that completed work is stacked onto so dependent issues build on
  each other. It's never merged to your default branch.
- **Issue label state machine:**
  `agent:draft` → *(you promote)* → `agent:ready` → `agent:claimed` → `agent:pr-open` →
  `agent:integrated` (+ issue closed). `agent:blocked` is terminal (needs you).
  `Depends-on: #N` lines in an issue body order the queue.
- **Two human gates:** promotion (`draft → ready`) controls *what gets built*; merging PRs
  controls *what reaches your main branch*.
- **Volumes.** `~/.claude` (auth/history/gh config) persists in a per-repo named volume;
  `/workspace` is a fresh volume each launch. `down --purge` drops the home volume too.
- **Interaction.** You attach via `docker exec` + tmux — there's **no listening network
  service** (no sshd, nothing bound).

---

## Language toolchains

Baked into the image (the sandboxed agent **can't** self-install — non-root, read-only
rootfs, locked-down egress, all verified):

| Available | Notes |
|---|---|
| **Node 20 + npm/npx** | JS/TS deps + tests |
| **Go 1.23** | `go build` / `go test`; modules via `proxy.golang.org` |
| **Rust (stable) + cargo** | `cargo build` / `cargo test`; crates via `crates.io` |
| **C toolchain** (`build-essential`, `pkg-config`, `libssl-dev`), **make** | cgo / native crates |
| **git, gh** | version control + GitHub |
| **python3** | interpreter only — **no `pip`** (stdlib-only) |

Dependency fetches go through the firewall allowlist, and `go test` / `cargo test` run
inside the sandbox (toolchain temp is redirected to an exec-capable dir so the `noexec`
`/tmp` hardening stays in place).

**To add another language:** add its toolchain to the [`Dockerfile`](Dockerfile) and its
package registry host(s) to `ALLOWED_DOMAINS` in
[`docker/init-firewall.sh`](docker/init-firewall.sh), then rebuild. (Toolchains must be
added at build time — the agent can't acquire them at runtime, by design.)

---

## Keeping Claude Code current

The version is pinned for reproducibility (a new release could change plugin/`-p`/OAuth
behavior). Update on demand:

```bash
bin/claude-box build --latest        # resolve newest from npm, rebuild
bin/claude-box up you/repo --latest  # same, then launch
```

`--latest` queries npm for the newest version and pins *that* into the build (a plain
`@latest` would be silently cached and not actually update). After a big jump, re-run the
[gates](#verifying-the-build-test-gates); if a release ever regresses, pin back with
`bin/claude-box build` (default version) or `docker build --build-arg CLAUDE_CODE_VERSION=<good>`.

---

## Configuration

Override via environment variables:

| Variable | Default | Effect |
|---|---|---|
| `CLAUDE_BOX_SECRETS` | `./secrets` | Folder holding `oauth_token`/`anthropic_key`/`gh_token` |
| `CLAUDE_BOX_IMAGE` | `claude-box:latest` | Image tag |
| `CLAUDE_BOX_MEM` / `CLAUDE_BOX_CPUS` / `CLAUDE_BOX_PIDS` | `6g` / `3` / `512` | Container resource limits |
| `CLAUDE_BOX_MODEL` | *(unset)* | Pin a default model, e.g. `claude-fable-5`. Unset = the credential's own default (Sonnet for the setup-token). Only set it to a model your box credential actually grants (see Models below). `/model` still overrides per session. |
| `CB_MAX_ISSUES` / `CB_MAX_TURNS` / `CB_TEST_CMD` / `CB_MAX_BUDGET_USD` | — | Orchestrator defaults (also CLI flags on `run`) |

To allow an additional egress host (e.g. a test dependency), add it to `ALLOWED_DOMAINS`
in `docker/init-firewall.sh` and rebuild.

### Models

Which models the box can use depends on its **credential** and on the pinned **Claude Code
version**:

- **`secrets/oauth_token`** (`claude setup-token`) — the programmatic/Agent-SDK path;
  defaults to **Sonnet** and may **not** include the newest models (e.g. `claude-fable-5`).
- **Interactive login** (`/login` inside the box, browser flow) — uses your full plan
  (e.g. Claude Max), which **does** include the newest models.
- **`secrets/anthropic_key`** (Console API key) — full model access, API billing.

So if `CLAUDE_BOX_MODEL=claude-fable-5` errors with *"may not have access"*, your box is on
the setup-token; either log in interactively in that box, or supply an API key. Leave
`CLAUDE_BOX_MODEL` unset to always use whatever the active credential grants.

The pin limits the menu too: an alias such as `opus` resolves only to models the installed
Claude Code version knows. At the current pin (`ARG CLAUDE_CODE_VERSION` in the
[`Dockerfile`](Dockerfile), 2.1.221) Fable 5.1 and the 5.5 models are unavailable — they
need Claude Code 2.1.257 (Fable 5.1) through 2.1.293 (Haiku 5.5). See
[Keeping Claude Code current](#keeping-claude-code-current).

---

## Security model

| Layer | Control |
|---|---|
| **Process** | runs as non-root `agent`; `--cap-drop=ALL` (only NET_ADMIN/NET_RAW/SETUID/SETGID/DAC_OVERRIDE for the root *entrypoint*, dropped before the agent runs); `--security-opt=no-new-privileges` |
| **Filesystem** | read-only rootfs; only `/workspace`, the `~/.claude` volume, and tmpfs `/tmp`,`/run` are writable; **Docker socket never mounted** |
| **Resources** | CPU / memory / PID limits cap runaway work and subagent fan-out |
| **Network** | bridge net (never host); default-deny egress allowlist; IPv6 rejected; firewall **fails closed** (container won't stay up if it can't verify) |
| **Credentials** | Claude key + one GitHub PAT scoped to your repos, injected as runtime secrets, never in the image |
| **Human gates** | you promote issues (`draft → ready`) and you merge PRs; the agent never merges to your default branch |

### Known limits

Open gaps as of 2026-12-04 (fixes are planned in [`docs/plans/`](docs/plans/) and
[`docs/ideation/`](docs/ideation/)):

- **Egress filters by IP, not by name.** Allowlisted names are resolved once at boot, and
  the package registries resolve to shared Cloudflare / Fastly addresses that also serve
  unrelated sites, so traffic to other sites on those CDNs gets through. DNS (port 53) is
  open to any resolver. Treat the firewall as a guard against accidents, not against
  deliberate exfiltration.
- **The outer boundary is Docker Desktop's VM**, shared by every box, which can see
  `/Users` by default. Keep Docker Desktop current (CVE-2025-9074 is fixed in 4.44.3).
- **Credentials are readable inside the box.** The agent can read the Claude credential
  and the GitHub token (`~/.claude-box.env`, `~/.git-credentials`), so the token's
  repository scope is the blast radius. Don't give it write access to this repo.
- **The human gates are conventions.** With your own PAT the agent *could* push to the
  default branch or apply `agent:ready`; only branch protection on GitHub enforces them.

---

## Troubleshooting

| Symptom | Fix |
|---|---|
| `GitHub not authenticated in the sandbox` | Add `secrets/gh_token` and re-`up`. The token must cover this repo with Issues/Contents/PR write. |
| Clone is empty / on `master` right after `up` | A brand-new fine-grained token can be briefly un-propagated; the entrypoint retries automatically — wait a few seconds and re-check `status`, or re-`up`. |
| Plugin skills don't appear (`/ce` finds nothing) | `/exit` Claude and relaunch it — the first session in a fresh container can race plugin registration. `/plugin → Installed` should show `compound-engineering · enabled` regardless. |
| `attach` says `no sessions` | The last shell was `exit`-ed, ending the tmux session (container/files untouched). Recreate: `docker exec -it -u agent claude-box-<owner>-<repo> tmux new-session -A -s box -c /workspace/<repo>`. Prefer detaching with `Ctrl-b d`. |
| Claude asks for permission confirmations in the box | Shouldn't happen — `bypassPermissions` is the baked-in default (incl. subagents). If you see prompts, you're on an **old container**: re-`up` it to pick up the current image. Avoid relying on the shift+tab *toggle* — it doesn't propagate to subagents; the default/flag does. |
| `CLAUDE_BOX_MODEL=claude-fable-5` → *"may not have access"* | Your box credential (the `setup-token`) doesn't grant that model. Log in interactively (`/login`) in the box, or use an API key (`secrets/anthropic_key`); or leave `CLAUDE_BOX_MODEL` unset. See [Models](#models). |
| A test fails with `permission denied` running a built binary | Build/run inside `/workspace` (not `/tmp`, which is `noexec`). The Go/Rust toolchains already redirect their temp; custom tooling should too. |
| `another run holds the lease (agent/lock)` | A prior `run` didn't release it; if stale, `bin/claude-box run <repo> --force-lease`. |
| A registry/host is blocked | Add it to `ALLOWED_DOMAINS` in `docker/init-firewall.sh` and rebuild. |
| After `--latest`, something regressed | Pin back: `bin/claude-box build` (default version) or `--build-arg CLAUDE_CODE_VERSION=<known-good>`. |

---

## Verifying the build (test gates)

Each gate builds the image and checks a layer end-to-end (all need a Claude credential in
`secrets/`; some need `gh_token`):

```bash
docker/smoke-test.sh    # container + firewall (fails closed) + non-root + claude -p
docker/launch-test.sh   # launcher: up, clone-on-launch, read-only rootfs, claude -p in repo
docker/plugin-test.sh   # compound-engineering loads + ce-* commands available
docker/plan-test.sh     # planning mode decomposes a goal into a structured issue plan
```

---

## Project layout

```
bin/claude-box            launcher (build/up/attach/shell/plan/promote/run/status/down)
Dockerfile                the hardened image (base + firewall + auth + plugins + toolchains)
docker/
  init-firewall.sh        default-deny egress allowlist (fail-closed)
  entrypoint.sh           root: firewall + creds -> gosu-drop to non-root agent
  seed-plugins.sh         build-time compound-engineering seed
  cb-ensure-labels        idempotent issue-label bootstrap
  *-test.sh               the gates above
orchestrator/loop.sh      the autonomous backlog loop (cb-orchestrator)
agent/
  CLAUDE.md               agent operating model (copied into the image; no session loads it yet)
  prompts/                planning.md, execution.md (mode system prompts)
  settings.json           enabledPlugins manifest
secrets/                  oauth_token / anthropic_key / gh_token (git-ignored)
docs/                     ideation, requirements, and the implementation plan
```

See the [implementation plan](docs/plans/2026-06-08-001-feat-sandboxed-autonomous-claude-docker-plan.md)
and [requirements](docs/brainstorms/2026-06-08-sandboxed-claude-docker-requirements.md) for
the design rationale and decisions.

---

## License

[MIT](LICENSE) for this project's own work. The `Dockerfile` and `docker/init-firewall.sh`
started as forks of the reference devcontainer in
[anthropics/claude-code](https://github.com/anthropics/claude-code/tree/main/.devcontainer),
which is © Anthropic PBC, all rights reserved, and subject to Anthropic's Commercial Terms of
Service; the parts taken from it stay under those terms.
