set -eu
jq -e . /etc/claude-code/managed-settings.json >/dev/null
test "$(stat -c %U:%G:%a /etc/claude-code/managed-settings.json)" = root:root:644
for f in /usr/local/bin/entrypoint.sh /usr/local/bin/init-firewall.sh /usr/local/bin/cb-exec \
         /usr/local/bin/cb-git-credential /usr/local/bin/cb-build-context /usr/local/bin/cb-plan \
         /usr/local/bin/cb-orchestrator /opt/claude-box/hooks/merge-gate.sh; do
  bash -n "$f"
  test "$(head -n1 "$f")" = '#!/bin/bash'
done
! grep -rq 'claude-box\.env' /etc/zsh /etc/claude-box /usr/local/bin
seed_id="$(jq -re '.plugins | keys | select(length==1) | .[0]' /opt/claude-seed/installed_plugins.json)"
managed_id="$(jq -re '.enabledPlugins | keys | select(length==1) | .[0]' /etc/claude-code/managed-settings.json)"
test "$seed_id" = "$managed_id"
! command -v sudo >/dev/null
test ! -e /etc/sudoers.d
test "$(stat -c %s /etc/claude-code/CLAUDE.md)" -lt 4096
grep -q 'CLAUDE_BOX_SENTINEL' /etc/claude-code/CLAUDE.md
/opt/claude-box/hooks/merge-gate-test.sh
CLAUDE_CONFIG_DIR=/tmp/cc-smoke claude --version
rm -rf /tmp/cc-smoke
