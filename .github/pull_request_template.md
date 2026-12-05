## What and why

<!-- What does this change, and why? Link the issue it closes, e.g. "Closes #123". -->

## Checks run

<!-- Tick what you ran; CONTRIBUTING.md has the exact commands. -->

- [ ] `shellcheck bin/claude-box docker/*.sh orchestrator/loop.sh`
- [ ] hadolint on the `Dockerfile`
- [ ] `docker build -t claude-box:dev . && docker/boot-test.sh claude-box:dev`
- [ ] Gate scripts for the parts this touches (`docker/smoke-test.sh`, `launch-test.sh`,
      `plugin-test.sh`, `plan-test.sh`; they need a non-empty Claude credential), or none apply
- [ ] Host-side scripts changed? Ran them with macOS's `/bin/bash` (3.2)

## Docs

- [ ] README, CONTRIBUTING.md or SECURITY.md updated where commands, behaviour or known
      limits changed
- [ ] CHANGELOG.md updated under Unreleased, if users will notice the change

## No secrets or personal details

- [ ] No tokens, personal paths, hostnames or email addresses in the diff, commit messages,
      logs or screenshots
