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

If both files exist, the OAuth token wins (the entrypoint omits the API key so billing
stays on the subscription). Note: from 2026-06-15, `claude -p` on a subscription draws
from a separate monthly Agent-SDK credit pool.

## GitHub token

```bash
# Fine-grained PAT — scoped to ONE repo, with:
#   Issues: Read & write · Contents: Read & write · Pull requests: Read & write
#   Metadata: Read (auto). Short expiry (7–30 days).
printf '%s' 'github_pat_...' > secrets/gh_token
chmod 600 secrets/gh_token
```

The launcher mounts these to `/run/secrets/*` inside the container; the entrypoint reads
the Claude credential into the agent's environment and authenticates `gh` via stdin —
never into image layers, argv, or remote URLs.
