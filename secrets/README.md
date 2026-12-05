# Secrets

This directory holds the two credential files the container reads at runtime as Docker
secrets. **These files are git-ignored and must never be committed.**

## Claude credential — pick ONE

**Preferred: subscription OAuth token** (uses your Claude Pro/Max allowance, not API credits).
Run on a browser-capable machine that has Claude Code:

```bash
claude setup-token        # opens a browser to authorize; prints a long-lived token
# copy the printed token (starts with sk-ant-oat...) into the file — no trailing newline:
printf '%s' 'sk-ant-oat...' > secrets/oauth_token
chmod 600 secrets/oauth_token
```

**Alternative: API key** (pay-per-use API billing from the Anthropic Console):

```bash
printf '%s' 'sk-ant-...' > secrets/anthropic_key
chmod 600 secrets/anthropic_key
```

**Interactive alternative: `/login` inside the box.** Create an *empty* `oauth_token`
(`: > secrets/oauth_token`) and run `/login` once in each box; the login persists in that
box's home volume (`/home/agent`) until `down --purge`. Keep the file empty — an injected
token overrides `/login`.

If both files exist, the OAuth token wins (the entrypoint omits the API key so billing
stays on the subscription). Note: from 2026-06-15, `claude -p` on a subscription draws
from a separate monthly Agent-SDK credit pool.

## GitHub token

```bash
# Fine-grained PAT — "Only select repositories": the repos you work on in boxes
# (never the claude-box repo itself), with:
#   Issues: Read & write · Contents: Read & write · Pull requests: Read & write
#   Metadata: Read (auto). Short expiry (7–30 days).
printf '%s' 'github_pat_...' > secrets/gh_token
chmod 600 secrets/gh_token
```

The launcher mounts these read-only at `/run/secrets/*`. The entrypoint reads them as root
and hands them to the agent: the Claude credential and `GH_TOKEN` go into
`~/.claude-box.env` (sourced by agent shells), and the GitHub token into
`~/.git-credentials`, both on the box's home volume. They never enter image layers, argv
or remote URLs, but the agent can read them, so the token's scope is the blast radius.
