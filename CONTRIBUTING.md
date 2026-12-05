# Contributing to claude-box

Thanks for helping. claude-box has a single maintainer, so a little coordination up front
saves everyone time.

## Before you start

- **Open an issue before a large change**, such as a new subcommand, a change to the
  firewall, the entrypoint or the issue loop's label state machine, a new toolchain, or
  anything that lets the box reach or run more than it does today. Agreeing on the approach
  first saves a pull request that can't be merged. Small fixes, such as a typo, a docs
  correction or an obvious bug, can go straight to a pull request.
- **Security problems don't go in issues.** Report them privately, as
  [SECURITY.md](SECURITY.md) describes.
- Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## Checks before a pull request

Run these from the repo root. CI runs the same three for every push to `main` and every
pull request.

```bash
shellcheck bin/claude-box docker/*.sh orchestrator/loop.sh
docker run --rm -i hadolint/hadolint:v2.15.1@sha256:32dac94127fd60b7b7e3fbfc65e1383b9b5e25c9bfd7b8536de7a539fe68a12d < Dockerfile
docker build -t claude-box:dev . && docker/boot-test.sh claude-box:dev
```

The hadolint image is the one CI pins in
[`.github/workflows/ci.yml`](.github/workflows/ci.yml), so you get the same result. The boot
test needs no credentials: it boots a box through the launcher against a public repo, checks
the firewall, the non-root user and the read-only root filesystem among other things, and
removes the box when it's done. On a Linux host, load the legacy iptables modules first, as
CI does: the image's firewall uses legacy iptables and a container can't load kernel
modules. Docker Desktop's VM already has them.

```bash
sudo modprobe -a ip_tables iptable_filter ip6_tables ip6table_filter
```

When a change touches what they cover, also run the gate scripts from the README's
[Verifying the build](README.md#verifying-the-build-test-gates). Their Claude steps need a
non-empty `secrets/oauth_token` (from `claude setup-token`) or `secrets/anthropic_key`:
each gate boots a fresh box, so a `/login` done in another box doesn't carry over. With an
empty `oauth_token`, as in the `/login` setup, `smoke-test.sh` and `launch-test.sh` skip
their `claude -p` step and `plugin-test.sh` and `plan-test.sh` skip entirely.

| If you changed | Run |
|---|---|
| `Dockerfile`, `docker/entrypoint.sh`, `docker/init-firewall.sh` | `docker/smoke-test.sh` |
| `bin/claude-box` | `docker/launch-test.sh` |
| `docker/seed-plugins.sh`, `agent/settings.json` | `docker/plugin-test.sh` |
| `agent/prompts/planning.md`, the `plan` subcommand | `docker/plan-test.sh` |

`orchestrator/loop.sh` has no automated gate yet. If you change it, say in the pull request
how you exercised it, for example against a throwaway repo with a token scoped to that repo
alone.

## Shell scripts

Follow the existing scripts: `set -euo pipefail`, and comments that say why, not what.

- **Host-side scripts stay bash 3.2 compatible.** `bin/claude-box` and the
  `docker/*-test.sh` scripts run on the user's Mac, where their `#!/usr/bin/env bash`
  shebang finds the bash 3.2 that macOS ships as `/bin/bash` unless a newer bash comes first
  on `PATH`. So: no `mapfile` or `readarray`, no associative arrays (`declare -A`), no
  `${var,,}` or `${var^^}`, and expand an array that may be empty as
  `${arr[@]+"${arr[@]}"}`, because bash before 4.4 treats an empty `"${arr[@]}"` as unbound
  under `set -u`. CI runs a newer bash and won't catch any of this, so run a changed
  host-side script with `/bin/bash` on a Mac before you open the pull request.
- **Scripts that only run inside the image** (`docker/entrypoint.sh`,
  `docker/init-firewall.sh`, `docker/seed-plugins.sh`, `docker/cb-ensure-labels.sh` and
  `orchestrator/loop.sh`) run under the image's Debian bash and can use newer features.
  The two that run as root, `entrypoint.sh` and `init-firewall.sh`, start with `#!/bin/bash`
  rather than `#!/usr/bin/env bash`, so root never looks bash up through the image's
  `PATH`, which ends with agent-writable directories. Keep it that way.

## Adding a toolchain or an allowlisted host

The agent can't use the system package manager (it is non-root and the root filesystem is
read-only), and the firewall's allowlist is part of the image, so both happen at build
time:

1. **Toolchain:** install it in the [`Dockerfile`](Dockerfile), pinned to a version, and to
   a checksum where the vendor publishes one. Point its caches and install targets at the
   agent's home, as `GOPATH` and `CARGO_HOME` do, and keep its binaries out of
   agent-writable directories.
2. **Host:** add the package registry or service to `ALLOWED_DOMAINS` in
   [`docker/init-firewall.sh`](docker/init-firewall.sh). The firewall resolves each name
   once at boot and allows the addresses it gets back, so a host on a shared CDN opens
   every site on those addresses (see [Known limits](README.md#known-limits)). Say in the
   pull request why the box needs it.
3. **README:** update the [Language toolchains](README.md#language-toolchains) table, and
   the Network row of the [Security model](README.md#security-model) if the set of reachable
   services changes.

Then rebuild and run the boot test and `docker/smoke-test.sh`.

## Commit messages

Use [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/), as the history
does (`git log --oneline`): `type(scope): summary`, lower case, imperative, no full stop.
The types in use are `feat`, `fix`, `docs`, `refactor` and `chore`, and the scope names the
area:

```text
fix(security): run the root stage on a fixed system PATH; drop sudo
fix(entrypoint): reconcile seeded plugin install records on every start
chore(image): bump pinned Claude Code to 2.1.221
```

Use the body to say why, and how you verified the change.

## No secrets or personal details

Never commit anything from `secrets/`: it is git-ignored apart from its `README.md` and
`.gitkeep`, and should stay that way. Keep tokens, absolute paths from your machine (home or
temp directories), hostnames and email addresses out of code, docs, test output and commit
messages. Read `git diff --staged` before you commit.

## Design history

[`docs/`](docs/README.md) holds the project's design history: ideation, requirements and
plans written with the compound-engineering plugin's ideate, brainstorm and plan flow. You
don't need it to contribute, but it explains why things are the way they are.

## License

claude-box is [MIT licensed](LICENSE), and so are contributions to it: by opening a pull
request you agree to license your contribution under the MIT License, and confirm you have
the right to.
