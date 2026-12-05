# Changelog

All notable changes to claude-box are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/). There are no releases yet, so
everything so far is under Unreleased.

## [Unreleased]

### Added

- `bin/claude-box`, the launcher: `build`, `up`, `attach`, `shell`, `plan`, `promote`,
  `run`, `status` and `down`. One box per repo with a fresh clone at every `up`; you attach
  through `docker exec` and tmux, and the box runs no listening service.
- The hardened image: a non-root `agent` user, a read-only root filesystem, all
  capabilities dropped except the few the root entrypoint needs before it hands over to the
  agent through gosu, `no-new-privileges`, no Docker socket, and CPU, memory and PID limits.
- A default-deny egress firewall (`docker/init-firewall.sh`) that allows GitHub, Anthropic
  and the npm, PyPI, Go and crates.io registries, rejects IPv6, and fails closed: the box
  doesn't stay up if the firewall can't verify itself at boot.
- Credentials injected at runtime and never baked into the image: a Claude subscription
  token from `claude setup-token`, an API key or an interactive `/login` in the box, plus a
  fine-grained GitHub token.
- Planning mode: `plan` turns a goal into `agent:draft` issues, or only proposes them with
  `--dry-run`, and `promote` admits an issue to the queue.
- The issue loop (`run`, `orchestrator/loop.sh`): works `agent:ready` issues into one pull
  request each against the default branch and stacks finished work on `agent/integration`;
  an issue it can't finish is labelled `agent:blocked` with a comment. State lives in labels
  and pushed branches, so rerunning after a crash opens no duplicate PRs; the issue that was
  in progress stays `agent:claimed` (or `agent:pr-open`) until you relabel it
  `agent:ready`. A repo lease stops a run started while another holds it, though two runs
  started at the same moment can both take it.
- A build-time seed of the compound-engineering plugin, loaded through
  `CLAUDE_CODE_PLUGIN_SEED_DIR` and reconciled with the box's home volume on every start.
- Go and Rust toolchains, plus a C toolchain for cgo and native crates, so the agent can
  build and test inside the box.
- `build --latest` and `up --latest` to pin the newest Claude Code, `CLAUDE_BOX_MODEL` to
  set a default model, and permission prompts turned off by default inside the box.
- Gate scripts: `docker/smoke-test.sh`, `launch-test.sh`, `plugin-test.sh` and
  `plan-test.sh`, plus `docker/boot-test.sh`, which needs no credentials: it boots a box
  through the launcher and checks the firewall, the user, the seccomp filter, the filesystem
  and the toolchains.
- Docs: a README that covers setup, both workflows, tmux, configuration, troubleshooting
  and a Known limits section; `secrets/README.md`; and the design history under `docs/`.
- CI for every push to main and every pull request (shellcheck, hadolint, and an image
  build with the boot test), Dependabot, issue forms, and contributor, security and
  code-of-conduct guides.
- The MIT license, and a notice that claude-box is an unofficial project.

### Changed

- Base image: Node 24 on Debian bookworm, pinned by digest (was `node:20-bookworm`, by tag).
- Claude Code 2.1.332 (was 2.1.221), which knows Fable 5.2 (the default Fable model since
  2.1.321), Fable 5.1 and the 5.5 models.
- Go 1.27.4 (was 1.23.4).
- The firewall's boot self-check reaches api.github.com through `/rate_limit`, which costs
  no API quota, so a boot spends one unauthenticated GitHub API call instead of two.
- `up` refuses `git@…`, `ssh://…`, `git://…` and `http://…` repo specs, which could never
  clone: the box reaches GitHub over HTTPS only, so `<repo>` is `owner/name` or an
  `https://github.com/owner/name` URL.
- With GitHub's Actions ranges out of the allow set (see Security), the box also can't
  reach the storage behind Actions logs and artifacts, so `gh run view --log`,
  `gh run view --log-failed` and `gh run download` don't work inside a box. Read Actions
  logs on the host or in the browser.

### Fixed

- The image build no longer fails on a slow connection while it clones the plugin
  marketplace: the clone gets 10 minutes instead of Claude Code's default 2.
- `/login`'s code exchange and token refresh go to `platform.claude.com`, which is now in
  the firewall's allowlist; they worked before only because it shares an address with
  `api.anthropic.com`.

### Security

- claude.ai connectors are disabled in the box's settings, and so is the claude.ai plugin
  and skill sync that Claude Code turns on by default for Claude account sign-ins from
  2.1.275.
- The entrypoint's root stage runs on a fixed system `PATH`, so a binary the agent plants in
  its home volume can't run as root at the next start, and the agent-writable directories
  come last on the image's `PATH`.
- `sudo` and its passwordless grant for the firewall script are removed from the image.
- Boxes run under Docker's default seccomp profile: `up` asks for it explicitly
  (`--security-opt=seccomp=builtin`) because Docker Desktop's daemon defaults to an
  unconfined profile, with no syscall filter. The boot test checks that PID 1 runs under a
  seccomp filter.
- Egress is narrower. Allowlisted addresses are reachable on TCP 443 only (no HTTP, SSH,
  QUIC or ICMP); GitHub's Actions runner ranges are out of the allow set (about 5,800
  entries down to about 160); and the rule that opened the Docker host's /24 is gone, so
  boxes can't reach each other or the gateway except for DNS. The boot self-check now also
  fails if an allowlisted host answers on port 80, and it counts a target that must be
  blocked as blocked only when the connection is refused or times out: any HTTP answer
  stops the box.
- The Go download is checked against its published sha256 before it is unpacked.

[Unreleased]: https://github.com/battle-slug/claude-box/commits/main
