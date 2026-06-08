# Secrets

This directory holds the two credential files the container reads at runtime as Docker
secrets. **These files are git-ignored and must never be committed.**

Create them locally:

```bash
# Anthropic API key (API billing; always used in `claude -p`, no prompt)
printf '%s' 'sk-ant-...' > secrets/anthropic_key

# GitHub fine-grained PAT — scoped to ONE repo, with:
#   Issues: Read & write · Contents: Read & write · Pull requests: Read & write
#   Metadata: Read (auto). Short expiry (7–30 days).
printf '%s' 'github_pat_...' > secrets/gh_token

chmod 600 secrets/anthropic_key secrets/gh_token
```

The launcher mounts these to `/run/secrets/anthropic_key` and `/run/secrets/gh_token`
inside the container; the entrypoint reads them into the agent's environment (the key)
and authenticates `gh` via stdin (the token) — never into image layers, argv, or remote
URLs.

> Subscription billing alternative: instead of `anthropic_key`, run `claude setup-token`
> on a browser-capable machine and place the resulting token in `secrets/oauth_token`
> (wired in a later phase). Note the separate monthly Agent-SDK credit pool (from
> 2026-06-15) for `claude -p` on subscription plans.
