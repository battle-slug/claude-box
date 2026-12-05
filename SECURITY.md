# Security policy

claude-box exists to contain an autonomous agent, so a gap in that containment is the most
useful thing you can report. Thank you for taking the time.

## Reporting a vulnerability

Report it privately through GitHub's form:
<https://github.com/battle-slug/claude-box/security/advisories/new>

That form is the only channel. Please don't describe a vulnerability in a public issue, pull
request or discussion, and don't send it by email.

A useful report says:

- what an attacker can do, and from where: the agent inside a box, a repository's contents,
  an issue's text, a crafted repo name, and so on;
- how to reproduce it, ideally starting from a fresh `docker build`;
- the claude-box commit (`git rev-parse --short HEAD`), your Docker Desktop version and the
  Claude Code version in the box (`claude --version`).

Remove tokens and personal paths from any logs you attach.

## Supported versions

| Version | Supported |
|---|---|
| `main` branch | Yes |
| Latest release | Yes |
| Anything older | No. Update first and check the problem is still there. |

## Scope

In scope:

- Escaping the container to Docker Desktop's VM or to the host.
- Bypassing the egress firewall (`docker/init-firewall.sh`) beyond what the README's
  [Known limits](README.md#known-limits) describe.
- The agent reading host files or credentials beyond what Known limits documents.
- Command injection through repo names, issue text or other inputs into the launcher
  (`bin/claude-box`) or the orchestrator (`orchestrator/loop.sh`).

Out of scope:

- Everything listed under [Known limits](README.md#known-limits), such as egress filtered by
  IP address rather than by name, Docker Desktop's VM as the outer boundary, credentials the
  agent can read inside its own box, and human gates that GitHub enforces only in part
  (branch protection can enforce the merge gate; nothing on GitHub enforces the promote
  gate while the token has Issues: write). Fixes for some are planned in the
  [seal-the-image plan](docs/plans/2026-10-05-001-feat-seal-the-image-plan.md): DNS egress
  (decision D3), the merge gate (D1) and configuration left on the home volume. The rest are
  accepted trade-offs, with ideas in [`docs/ideation/`](docs/ideation/).
- Bugs in Docker Desktop, Claude Code or GitHub themselves. Report those upstream:
  [Docker](https://www.docker.com/trust/vulnerability-disclosure-policy/),
  [Claude Code](https://github.com/anthropics/claude-code/security/policy),
  [GitHub](https://bounty.github.com/).

## What to expect

claude-box has a single maintainer, so responses are best effort and there are no promised
timelines. When a report is confirmed, the fix lands on `main` and the advisory is published
with credit to you, unless you'd rather not be named.
