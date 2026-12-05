# claude-box

[![CI](https://github.com/battle-slug/claude-box/actions/workflows/ci.yml/badge.svg)](https://github.com/battle-slug/claude-box/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**Run Claude Code unattended (`--dangerously-skip-permissions`, "YOLO mode") in a hardened
Docker sandbox on your Mac, and turn labelled GitHub issues into pull requests you review.**

- **Clone-in, PR-out.** Each box clones one GitHub repo fresh. No folder from your Mac is
  mounted (only your credential files, read-only), and work leaves only as pushed branches
  and pull requests, which you merge.
- **Interactive or queued.** Drive Claude yourself in tmux, or `plan` → `promote` → `run`
  to have it work a queue of issues into one PR each while you're away.
- **Hardened.** Started from Anthropic's reference devcontainer and tightened: non-root,
  read-only root filesystem, capabilities dropped before the agent starts, no Docker
  socket, CPU/memory/PID limits, and a fail-closed, default-deny egress firewall (HTTPS
  only, to Anthropic, GitHub and the package registries).

Read the [known limits](#known-limits) first: the firewall filters by IP address, so it
narrows egress but is **not** an exfiltration barrier, and the agent can read its own tokens.

> **Unofficial.** claude-box is an independent project, not affiliated with or endorsed by
> Anthropic. Claude and Claude Code are trademarks of Anthropic.

## Quick start

Needs macOS with Docker Desktop, and a Claude subscription or API key.

```bash
git clone https://github.com/battle-slug/claude-box.git && cd claude-box
: > secrets/oauth_token               # empty file: you'll log in with /login inside the box
bin/claude-box up you/your-repo       # first run builds the image (~3.5 GB, 10–20 minutes)
bin/claude-box attach you/your-repo   # tmux shell in the fresh clone; detach with Ctrl-b d
claude                                # /login once per box; permission prompts are already off
```

That's enough for a public repo. To clone private repos, push branches or run the issue
loop, add a GitHub token: see [Getting started](#getting-started).

## How it compares

|  | claude-box | Claude Code sandbox (`/sandbox`, `srt`) | Reference devcontainer | Docker Sandboxes (`sbx`) |
|---|---|---|---|---|
| **Isolation** | Container in Docker Desktop's VM | OS sandbox (Seatbelt / bubblewrap), no container | Container | A microVM per session |
| **Your files** | Not mounted: a fresh clone, work leaves as PRs | Your working copy | Workspace bind-mounted | Current directory mounted read-write |
| **Egress** | Default-deny IP allowlist, HTTPS only | Proxy with a hostname allowlist | Default-deny IP allowlist | Default-deny policy |
| **Claude credential** | Readable inside the box | Can be masked with deny rules | Inside the container | Stays on the host |
| **Issue → PR queue** | Built in, with two human gates | — | — | — |
| **Runs on** | macOS + Docker Desktop | macOS, Linux, WSL2 | Any Docker host | macOS (Apple silicon), Windows 11, Ubuntu |

Something else may fit better:

- **Keep working in your own checkout, without Docker:** Claude Code's built-in sandbox.
  For unattended runs, Anthropic points to `srt claude`, which wraps the whole process.
- **VM-grade isolation per session, or Windows and Linux support:** Docker Sandboxes.
- **Issues to PRs without running anything locally:** Claude Code on the web, or
  [claude-code-action](https://github.com/anthropics/claude-code-action) on GitHub's runners.
- **A general-purpose Claude Code Docker environment on Linux or macOS:**
  [RchGrav/claudebox](https://github.com/RchGrav/claudebox).

## Security model

| Layer | Control |
|---|---|
| **Process** | runs as non-root `agent`; `--cap-drop=ALL` (only NET_ADMIN/NET_RAW/SETUID/SETGID/DAC_OVERRIDE for the root *entrypoint*, dropped before the agent runs); `--security-opt=no-new-privileges`; Docker's default seccomp profile, requested explicitly (`--security-opt=seccomp=builtin`) because Docker Desktop's daemon defaults to no syscall filter; no `sudo` in the image |
| **Filesystem** | read-only rootfs; only `/workspace`, the agent's home directory `/home/agent` (a volume kept until `down --purge`), and tmpfs `/tmp`,`/run` are writable; **Docker socket never mounted** |
| **Resources** | CPU / memory / PID limits cap runaway work and subagent fan-out |
| **Network** | bridge net (never host); default-deny egress: TCP 443 only, to Anthropic, GitHub's web/API/git ranges and the package registries; other boxes and the VM's gateway are unreachable (beyond DNS); IPv6 rejected; firewall **fails closed** (container won't stay up if it can't verify) |
| **Credentials** | Claude key + one GitHub PAT scoped to your repos, injected as runtime secrets, never in the image |
| **Human gates** | you promote issues (`draft → ready`) and you merge PRs; the agent never merges to your default branch |

### Known limits

Open gaps as of 2026-12-05. Fixes for three of them are planned in the
[seal-the-image plan](docs/plans/2026-10-05-001-feat-seal-the-image-plan.md): DNS egress
(decision D3), the merge gate (D1) and configuration left on the home volume. The rest are
accepted trade-offs, with ideas in [`docs/ideation/`](docs/ideation/).

- **Egress filters by IP, not by name.** Allowlisted names are resolved once at boot, and
  the package registries resolve to shared Cloudflare / Fastly addresses that also serve
  unrelated sites, so HTTPS to other sites on those CDNs gets through. DNS (port 53) is
  open to any resolver, so data can also leave in DNS queries. On Docker Desktop, outbound
  port-53 traffic to any address is answered by Docker Desktop's own resolver, so only DNS
  queries leave that way; on Docker Engine on Linux, and possibly on OrbStack or Colima
  (untested), the firewall's DNS rule lets any TCP or UDP traffic on port 53 through to any
  address. Treat the firewall as a guard against accidents, not against deliberate
  exfiltration.
- **The outer boundary is Docker Desktop's VM**, shared by every box, which can see
  `/Users` by default. Keep Docker Desktop current (CVE-2025-9074 is fixed in 4.44.3).
- **Credentials are readable inside the box.** The agent can read the Claude credential
  and the GitHub token (`~/.claude-box.env`, `~/.git-credentials`), so the token's
  repository scope is the blast radius. Don't give it write access to this repo.
- **The home volume keeps what a session writes.** Settings hooks, plugins and shell rc
  files written under `/home/agent` run in every later session in that box, unattended
  runs included, and survive `down` and a fresh `up` until `down --purge`.
- **The human gates are conventions.** With your own PAT the agent *could* push to the
  default branch or apply `agent:ready`. Branch protection on the default branch can
  enforce the merge gate; nothing on GitHub enforces the promote gate while the token has
  Issues: write.
- **Pushed branches run your CI.** Branches the agent pushes (`work/issue-<N>` and
  `agent/integration` from the loop, any branch from a session) and the pull requests it
  opens trigger your repo's workflows on code it wrote, with the secrets those workflows
  get, outside the box and its firewall. Keep secrets out of jobs that run on the agent's
  branches, or require approval for them.
- **No Actions logs in the box.** GitHub serves Actions logs and artifacts from storage in
  its Actions address ranges, which the allowlist leaves out, so `gh run view --log`,
  `gh run view --log-failed` and `gh run download` don't work inside a box. Read Actions
  logs on the host or in the browser.

---

## Prerequisites

- **macOS** with **Docker Desktop** running (arm64 / Apple Silicon supported). CI also
  builds the image and boots it through the launcher on Linux for every push to main and
  every pull request; OrbStack, Colima, Linux desktops and WSL2 are untested so far, and
  reports are welcome.
- A **Claude subscription** (Pro/Max) *or* an **Anthropic API key**.
- A **GitHub fine-grained PAT** to clone private repos, create issues, push branches and
  open PRs. Not needed to try it on a public repo.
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
box's home volume (`/home/agent`) until `down --purge`.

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
| Shut the sandbox down | `bin/claude-box down <repo>` from the host (add `--purge` to wipe its home volume, `/home/agent`, too). **Push anything you want to keep first** — the repo clone is discarded. |

**If `attach` says `no sessions`:** the last shell in the session was `exit`-ed, which ends
the tmux session (the container and your `/workspace` files are untouched). Recreate it:

```bash
docker exec -it -u agent claude-box-<owner>-<repo> \
  tmux new-session -A -s box -c /workspace/<repo>
```

(`-A` = attach-or-create. Nothing is lost — same clone, same home directory.)

### Running more sessions — which kind do you need?

| Situation | What to use | Why |
|---|---|---|
| Another **pane/shell on the same work** (watch logs, run `git`/tests beside Claude) | tmux window: `Ctrl-b c`, or `bin/claude-box shell <repo>` from another terminal | Same container, same clone. Don't run two *Claudes* editing the same working tree — they'll fight over files and the git index. |
| A **second Claude working in parallel** on the same repo | Second container: `bin/claude-box up <repo> --name work2` → `attach work2` | Fully isolated: own fresh clone, own home volume, own resource limits. The two meet only via git push/PRs. Tear down with `down work2 --purge`. |
| A **different repo** | Just `up`/`attach` the other repo | One container per repo is the design. Box names fold case and punctuation, so `org/my_repo` and `org/my-repo` map to the same box and home volume: give one of them `--name`. |

Multi-container notes:
- **Host resources add up** — each box gets its own limits (default 6 GB / 3 CPUs). Stack
  several with smaller budgets: `CLAUDE_BOX_MEM=4g CLAUDE_BOX_CPUS=2 bin/claude-box up ...`.
- **Autonomous runs** (`claude-box run`) on the same repo from two containers: the repo
  lease stops a run started while another holds it, so it fails fast instead of
  duplicating PRs, but two runs started at the same moment can both take it. Interactive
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

State lives in issue labels and pushed branches, so rerunning after a crash doesn't open
duplicate PRs. The issue that was in progress stays `agent:claimed` (or `agent:pr-open`)
and isn't picked up again: relabel it `agent:ready` by hand.

---

## Command reference

```
bin/claude-box build [--no-cache] [--latest]
bin/claude-box up <repo> [--name N] [--build] [--latest]
bin/claude-box attach <repo|name>
bin/claude-box shell <repo|name>                 # one-off agent shell (non-tmux)
bin/claude-box plan <repo|name> "<goal>" [--dry-run]
bin/claude-box promote <repo|name> <issue#>      # agent:draft -> agent:ready
bin/claude-box run <repo|name> [--max-issues N] [--max-turns N] [--test-cmd CMD] [--dry-run] [--force-lease]
bin/claude-box status [<repo|name>]
bin/claude-box down <repo|name> [--purge]        # --purge also drops the home volume
bin/claude-box help
```

- `<repo>` is `owner/name` or an `https://github.com/owner/name` URL. The box reaches
  GitHub over HTTPS only, so SSH URLs and other git hosts can't be cloned; `up` refuses
  `git@…`, `ssh://…`, `git://…` and `http://…` specs.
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
- **Volumes.** The agent's whole home directory, `/home/agent`, persists in a named volume
  per box (`claude-box-<owner>-<repo>-home`): `~/.claude` (login, settings, history,
  plugins), the shell rc files, git's config and credentials, and the Go and Cargo caches.
  gh has no stored login: it uses `GH_TOKEN` from `~/.claude-box.env`, which the
  entrypoint rewrites at every start. `/workspace` is a fresh volume each launch. Plain
  `down` keeps the home volume; `down --purge` removes it.
- **Interaction.** You attach via `docker exec` + tmux — there's **no listening network
  service** (no sshd, nothing bound).

---

## Language toolchains

The agent can't use the system package manager (it is non-root and the root filesystem is
read-only), so toolchains are baked into the image at build time. It can still fetch
packages from the allowlisted registries, including ones that ship binaries, into its home
and `/workspace`, so treat the build-time rule as a convenience boundary, not a security
control.

| Available | Notes |
|---|---|
| **Node 24 + npm/npx** | JS/TS deps + tests |
| **Go 1.27** | `go build` / `go test`; modules via `proxy.golang.org` |
| **Rust (stable) + cargo** | `cargo build` / `cargo test`; crates via `crates.io` |
| **C toolchain** (`build-essential`, `pkg-config`, `libssl-dev`), **make** | cgo / native crates |
| **git, gh** | version control + GitHub |
| **python3** | interpreter only — **no `pip`** (stdlib-only) |

Dependency fetches go through the firewall allowlist, and `go test` / `cargo test` run
inside the sandbox (toolchain temp is redirected to an exec-capable dir so the `noexec`
`/tmp` hardening stays in place).

**To add another language:** add its toolchain to the [`Dockerfile`](Dockerfile) and its
package registry host(s) to `ALLOWED_DOMAINS` in
[`docker/init-firewall.sh`](docker/init-firewall.sh), then rebuild.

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
[gates](#verifying-the-build-test-gates). If a release ever regresses, pin back from the
checkout: `bin/claude-box build` rebuilds at the version the `Dockerfile` pins, and
`docker build --build-arg CLAUDE_CODE_VERSION=<good> -t claude-box:latest .` at any other.
Then re-`up` your boxes (`down`, then `up`) so they run the rebuilt image.

---

## Configuration

The launcher reads the `CLAUDE_BOX_*` variables from your shell. The `CB_*` variables are
the issue loop's settings inside the box, and the launcher doesn't pass them from your
shell:

| Variable | Default | Effect |
|---|---|---|
| `CLAUDE_BOX_SECRETS` | `./secrets` | Folder holding `oauth_token`/`anthropic_key`/`gh_token` |
| `CLAUDE_BOX_IMAGE` | `claude-box:latest` | Image tag |
| `CLAUDE_BOX_MEM` / `CLAUDE_BOX_CPUS` / `CLAUDE_BOX_PIDS` | `6g` / `3` / `512` | Container resource limits |
| `CLAUDE_BOX_MODEL` | *(unset)* | Pin a default model, e.g. `claude-fable-5-2`. Unset = the credential's own default (Sonnet for the setup-token). Only set it to a model your box credential actually grants (see Models below). `/model` still overrides per session. |
| `CB_MAX_ISSUES` / `CB_MAX_TURNS` / `CB_TEST_CMD` | `10` / `60` / *(unset)* | Issues per run, Claude turns per issue, and the test command (unset = no test gate). Set them for one run with `run --max-issues`, `--max-turns` and `--test-cmd`. |
| `CB_MAX_BUDGET_USD` | *(unset)* | Spending cap per issue, passed to Claude as `--max-budget-usd`. `run` has no flag for it yet; to use it now, run `CB_MAX_BUDGET_USD=<usd> cb-orchestrator` from the cloned repo in an attached shell. |

To allow an additional egress host (e.g. a test dependency), add it to `ALLOWED_DOMAINS`
in `docker/init-firewall.sh` and rebuild.

### Models

Which models the box can use depends on its **credential** and on the pinned **Claude Code
version**:

- **`secrets/oauth_token`** (`claude setup-token`) — the programmatic/Agent-SDK path;
  defaults to **Sonnet** and may **not** include every model on your plan (e.g.
  `claude-fable-5-2`).
- **Interactive login** (`/login` inside the box, browser flow) — uses your full plan
  (e.g. Claude Max), which **does** include them.
- **`secrets/anthropic_key`** (Console API key) — full model access, API billing.

So if `CLAUDE_BOX_MODEL=claude-fable-5-2` errors with *"may not have access"*, your box is
on the setup-token; either log in interactively in that box, or supply an API key. Leave
`CLAUDE_BOX_MODEL` unset to always use whatever the active credential grants.

The pin limits the menu too: an alias such as `opus` resolves only to models the installed
Claude Code version knows. The current pin (`ARG CLAUDE_CODE_VERSION` in the
[`Dockerfile`](Dockerfile), 2.1.332) knows Fable 5.2 (`claude-fable-5-2`, the default
Fable model since 2.1.321), Fable 5.1 and the 5.5 models; a model released after it needs
a newer pin. See [Keeping Claude Code current](#keeping-claude-code-current).

---

## Troubleshooting

| Symptom | Fix |
|---|---|
| `GitHub not authenticated in the sandbox` | Add `secrets/gh_token` and re-`up`. The token must cover this repo with Issues/Contents/PR write. |
| Clone is empty / on `master` right after `up` | A brand-new fine-grained token can be briefly un-propagated; the entrypoint retries automatically — wait a few seconds and re-check `status`, or re-`up`. |
| Plugin skills don't appear (`/ce` finds nothing) | `/exit` Claude and relaunch it — the first session in a fresh container can race plugin registration. `/plugin → Installed` should show `compound-engineering · enabled` regardless. |
| `attach` says `no sessions` | The last shell was `exit`-ed, ending the tmux session (container/files untouched). Recreate: `docker exec -it -u agent claude-box-<owner>-<repo> tmux new-session -A -s box -c /workspace/<repo>`. Prefer detaching with `Ctrl-b d`. |
| Claude asks for permission confirmations in the box | Shouldn't happen — `bypassPermissions` is the baked-in default (incl. subagents). If you see prompts, you're on an **old container**: re-`up` it to pick up the current image. Avoid relying on the shift+tab *toggle* — it doesn't propagate to subagents; the default/flag does. |
| `CLAUDE_BOX_MODEL=claude-fable-5-2` → *"may not have access"* | Your box credential (the `setup-token`) doesn't grant that model. Log in interactively (`/login`) in the box, or use an API key (`secrets/anthropic_key`); or leave `CLAUDE_BOX_MODEL` unset. See [Models](#models). |
| A test fails with `permission denied` running a built binary | Build/run inside `/workspace` (not `/tmp`, which is `noexec`). The Go/Rust toolchains already redirect their temp; custom tooling should too. |
| `another run holds the lease (agent/lock)` | A prior `run` didn't release it; if stale, `bin/claude-box run <repo> --force-lease`. |
| A registry/host is blocked | Add it to `ALLOWED_DOMAINS` in `docker/init-firewall.sh` and rebuild. |
| After `--latest`, something regressed | Pin back from the checkout: `bin/claude-box build` rebuilds at the `Dockerfile`'s pinned version, or `docker build --build-arg CLAUDE_CODE_VERSION=<known-good> -t claude-box:latest .` at another. Then re-`up` the box (`down`, then `up`). |

---

## Verifying the build (test gates)

`docker/boot-test.sh` needs no credentials, and CI runs it for every push to main and every
pull request. It boots a box through the launcher against a public repo and checks the
firewall, the non-root user, the seccomp filter, the read-only root filesystem and the
toolchains:

```bash
docker build -t claude-box:dev . && docker/boot-test.sh claude-box:dev
```

The other gates each build the image and check a layer end-to-end. Their Claude steps need
a non-empty `secrets/oauth_token` (from `claude setup-token`) or `secrets/anthropic_key`:
each gate boots a fresh box, so a `/login` done in another box doesn't carry over. An
empty `oauth_token`, as in the `/login` setup, counts as no credential: `smoke-test.sh` and
`launch-test.sh` then skip their `claude -p` step, and `plugin-test.sh` and `plan-test.sh`
skip entirely.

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
  cb-ensure-labels.sh     idempotent issue-label bootstrap
  boot-test.sh            credential-free boot check (run by CI)
  *-test.sh               the gates above
orchestrator/loop.sh      the autonomous backlog loop (cb-orchestrator)
agent/
  CLAUDE.md               agent operating model (copied into the image; no session loads it yet)
  prompts/                planning.md, execution.md (mode system prompts)
  settings.json           enabledPlugins manifest
secrets/                  oauth_token / anthropic_key / gh_token (git-ignored)
.github/                  CI, Dependabot, issue forms
docs/                     design history: ideation, requirements, plans (index: docs/README.md)
```

See the [implementation plan](docs/plans/2026-06-08-001-feat-sandboxed-autonomous-claude-docker-plan.md)
and [requirements](docs/brainstorms/2026-06-08-sandboxed-claude-docker-requirements.md) for
the design rationale and decisions, and [`docs/README.md`](docs/README.md) for the rest.
[CONTRIBUTING.md](CONTRIBUTING.md) covers the checks to run before a PR;
[SECURITY.md](SECURITY.md) covers reporting a vulnerability.

---

## License

[MIT](LICENSE) for this project's own work. The `Dockerfile` and `docker/init-firewall.sh`
started as forks of the reference devcontainer in
[anthropics/claude-code](https://github.com/anthropics/claude-code/tree/main/.devcontainer),
which is © Anthropic PBC, all rights reserved, and subject to Anthropic's Commercial Terms of
Service; the parts taken from it stay under those terms.
