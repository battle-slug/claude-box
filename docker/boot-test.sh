#!/usr/bin/env bash
#
# boot-test.sh — credential-free end-to-end check of a built image. Boots a real box
# through the launcher (so the real `docker run` flags are exercised) on a tiny public repo
# with an EMPTY oauth_token, then checks it from the outside: the box and its tmux
# session, the clone, the non-root agent without capabilities, the read-only rootfs, no
# Docker socket, no sudo, the egress firewall (what gets through and the rule shapes) and
# the pinned toolchain versions. Nothing here needs, reads or sends a Claude credential.
#
# CI runs it for every push to main and every pull request (Linux, Docker Engine); it also
# runs on macOS with Docker Desktop. It needs only bash, docker and this checkout, and it
# never builds: build the image first.
#
# Usage: docker/boot-test.sh [IMAGE]       (IMAGE defaults to claude-box:latest)
# Prints one PASS/FAIL line per check and a summary; exits 0 only if every check passes.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BOX="${ROOT}/bin/claude-box"
IMAGE="${1:-claude-box:latest}"
TEST_REPO="octocat/Hello-World"
CLONE="/workspace/Hello-World"
# Unique per run, so a leftover box or a parallel run never collides. The launcher turns
# it into the container claude-box-<name> and the home volume claude-box-<name>-home.
NAME="cb-boottest-$(date +%s)-$$"
CONTAINER="claude-box-${NAME}"
SECRETS=""
BOOT_LOG=""

PASSED=0
FAILED=0
pass() { printf 'PASS  %s\n' "$*"; PASSED=$((PASSED + 1)); }
fail() { printf 'FAIL  %s\n' "$*"; FAILED=$((FAILED + 1)); }
# check <description> <command...>: one PASS/FAIL line from the command's exit status.
check() {
  local desc="$1"; shift
  if "$@"; then pass "$desc"; else fail "$desc"; fi
}

cleanup() {
  "$BOX" down "$NAME" --purge >/dev/null 2>&1 || true
  if [[ -n "$SECRETS" ]]; then rm -rf "$SECRETS"; fi
}
trap cleanup EXIT

summary() {
  echo "==> ${PASSED} passed, ${FAILED} failed (${IMAGE})"
  if [[ "$FAILED" == 0 ]]; then exit 0; fi
  echo "--- boot log of ${CONTAINER} (last 40 lines):"
  [[ -n "$BOOT_LOG" ]] || BOOT_LOG="$(docker logs "$CONTAINER" 2>&1 | tail -n 40 || true)"
  printf '%s\n' "$BOOT_LOG" | sed 's/^/  | /'
  exit 1
}

# What the sandboxed session can do runs as the agent. Reading the firewall state needs
# NET_ADMIN, so those reads run as root, with absolute paths: the image PATH ends with
# agent-writable directories (see docker/entrypoint.sh).
as_agent() { docker exec -u agent "$CONTAINER" "$@"; }
as_root()  { docker exec -u root "$CONTAINER" "$@"; }

# --- boot ---------------------------------------------------------------------------
docker image inspect "$IMAGE" >/dev/null 2>&1 \
  || { fail "image ${IMAGE} exists (this test never builds; build it first)"; summary; }

# An empty oauth_token passes the launcher's credential check and authenticates nothing.
SECRETS="$(mktemp -d)"
: >"${SECRETS}/oauth_token"

echo "==> booting ${IMAGE}: bin/claude-box up ${TEST_REPO} --name ${NAME}"
if ! CLAUDE_BOX_SECRETS="$SECRETS" CLAUDE_BOX_IMAGE="$IMAGE" \
       "$BOX" up "$TEST_REPO" --name "$NAME"; then
  fail "launcher: up ${TEST_REPO} (the firewall fails closed; see the boot log)"
  summary
fi
pass "launcher: up ${TEST_REPO} --name ${NAME}"

# `up` waits at most 30 s for the clone; give the entrypoint up to 2 more minutes to log
# that it is ready (a slow resolver or clone on a busy CI runner).
running() {
  [[ "$(docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null)" == true ]]
}
# Tests read captured output through here-strings: `cmd | grep -q` under pipefail can fail
# when grep exits early and cmd dies of SIGPIPE.
logged_ready() {
  local log; log="$(docker logs "$CONTAINER" 2>&1 || true)"
  grep -q '^\[entrypoint\] ready' <<<"$log"
}
for _ in $(seq 1 60); do
  if ! running || logged_ready; then break; fi
  sleep 2
done

echo "==> box"
running || { fail "box ${CONTAINER} is running"; summary; }
pass "box ${CONTAINER} is running"
check "boot log shows the box ready" logged_ready
check "tmux session 'box' exists" as_agent tmux has-session -t box
if head="$(as_agent git -C "$CLONE" rev-parse --short HEAD 2>/dev/null)"; then
  pass "clone at ${CLONE} (HEAD ${head})"
else
  fail "clone at ${CLONE}"
fi

# --- privilege ----------------------------------------------------------------------
echo "==> privilege"
# One line per process: "<pid> <uid real eff saved fs> <CapEff> <NoNewPrivs> <name>". Every
# process, PID 1 included, must be the agent with an empty effective capability set and
# no_new_privs: the root stage hands over through gosu and leaves nothing behind.
# shellcheck disable=SC2016 # expanded by the box's sh, not here
PROC_SCAN='for d in /proc/[0-9]*; do
  cat "$d/status" 2>/dev/null | {
    name= uid= cap= nnp=
    while read -r k v rest; do
      case "$k" in
        Name:) name="$v${rest:+ $rest}" ;;
        Uid:) uid="$v $rest" ;;
        CapEff:) cap=$v ;;
        NoNewPrivs:) nnp=$v ;;
      esac
    done
    [ -z "$name" ] || echo "${d#/proc/} $uid $cap $nnp $name"
  }
done'
agent_uid="$(as_agent id -u 2>/dev/null || true)"
procs="$(as_agent sh -c "$PROC_SCAN" 2>/dev/null || true)"
bad="$(printf '%s\n' "$procs" | awk -v u="$agent_uid" 'NF >= 8 &&
  !($2 == u && $3 == u && $4 == u && $5 == u && $6 == "0000000000000000" && $7 == "1")')"
nprocs="$(printf '%s\n' "$procs" | awk 'NF >= 8' | wc -l | tr -d ' ')"
desc="processes run as agent (uid ${agent_uid:-?}) with CapEff 0 and no_new_privs"
if [[ -n "$agent_uid" && "$agent_uid" != 0 && -z "$bad" ]] \
   && awk '$1 == 1 { found = 1 } END { exit !found }' <<<"$procs"; then
  pass "all ${nprocs} ${desc}"
else
  fail "all ${desc}"
  printf '%s\n' "${bad:-$procs}" | sed 's/^/  | /'
fi

# shellcheck disable=SC2016 # an awk program for the box, not a shell expansion
root_opts="$(as_agent awk '$2 == "/" { print $4; exit }' /proc/mounts 2>/dev/null || true)"
if [[ "$root_opts" == ro || "$root_opts" == ro,* ]] \
   && ! as_agent touch /cb-boottest-probe 2>/dev/null; then
  pass "root filesystem is read-only"
else
  fail "root filesystem is read-only (mount options: ${root_opts:-?})"
fi
check "no Docker socket" as_agent sh -c '! test -e /var/run/docker.sock &&
  ! test -e /run/docker.sock && ! grep -q docker.sock /proc/self/mountinfo'
check "no sudo" as_agent sh -c '! command -v sudo >/dev/null 2>&1 &&
  ! test -e /usr/bin/sudo'
check "PID 1 runs under a seccomp filter" \
  as_agent grep -Eq '^Seccomp:[[:space:]]+2$' /proc/1/status
# claude.ai connectors and the claude.ai plugin and skill sync (on by default for Claude
# account sign-ins from Claude Code 2.1.275) stay off: the entrypoint merges
# agent/settings.json into the user settings at every start.
if as_agent jq -e '.disableClaudeAiConnectors == true and .syncClaudeAiPlugins == false
     and .syncClaudeAiSkills == false' /home/agent/.claude/settings.json >/dev/null 2>&1; then
  pass "settings: claude.ai connectors and plugin/skill sync are off"
else
  fail "settings: claude.ai connectors and plugin/skill sync are off"
fi

# --- firewall -----------------------------------------------------------------------
echo "==> firewall"
# GitHub's meta first, fetched inside the box (api.github.com is allowlisted), while the
# hourly quota is fresh: unauthenticated callers get 60 GitHub API requests an hour per IP,
# and every boot already spends one (/meta in init-firewall.sh). On 403 or 429 the quota
# is spent and retrying cannot help.
meta=""
meta_code=""
for _ in 1 2 3; do
  meta="$(as_agent curl -q -sS --max-time 20 -w '\n%{http_code}' \
            https://api.github.com/meta 2>/dev/null || true)"
  meta_code="$(tail -n 1 <<<"$meta")"
  if [[ "$meta_code" == 200 || "$meta_code" == 403 || "$meta_code" == 429 ]]; then break; fi
  sleep 5
done

# curl -q first, so no .curlrc can add a header or credential to these probes.
probe() { as_agent curl -q -sS -o /dev/null --max-time "$@"; }
# Blocked means curl could not connect: exit 7 (the REJECT rule) or 28 (timeout). Any other
# result fails: 0 is an answer, 6 is a DNS failure (proves nothing), 35/56 mean a TLS or
# read error after a connection was made.
check_blocked() {
  local url="$1" rc=0
  for _ in 1 2 3; do
    rc=0
    probe 10 "$url" >/dev/null 2>&1 || rc=$?
    if [[ "$rc" == 7 || "$rc" == 28 ]]; then
      pass "blocked: ${url} (curl exit ${rc})"; return
    fi
    if [[ "$rc" == 0 ]]; then break; fi # a real answer; retrying will not change it
    sleep 3
  done
  fail "blocked: ${url} (curl exit ${rc}, want 7 or 28)"
}
# Reachable means any HTTP answer at all; no credential or auth header is sent.
check_reachable() {
  local url="$1" out rc=0
  for _ in 1 2 3; do
    rc=0
    out="$(probe 15 -w 'HTTP %{http_code}' "$url" 2>&1)" || rc=$?
    if [[ "$rc" == 0 ]]; then pass "reachable: ${url} (${out})"; return; fi
    sleep 5
  done
  fail "reachable: ${url} (curl exit ${rc}: ${out%%$'\n'*})"
}
check_blocked https://example.com
check_blocked http://api.github.com
# api.github.com through /rate_limit, the one GitHub API path that costs no quota.
for url in https://api.github.com/rate_limit https://github.com/ \
           https://api.anthropic.com/ https://platform.claude.com/ \
           https://registry.npmjs.org/ https://pypi.org/ \
           https://proxy.golang.org/ https://index.crates.io/; do
  check_reachable "$url"
done

out_rules="$(as_root /usr/sbin/iptables -S OUTPUT 2>&1 || true)"
in_rules="$(as_root /usr/sbin/iptables -S INPUT 2>&1 || true)"
set_rule="$(grep -e '--match-set allowed-domains dst' <<<"$out_rules" || true)"
desc="iptables: OUTPUT policy DROP, allow-set rule tcp/443 only"
if [[ "$(grep -c . <<<"$set_rule")" == 1 ]] \
   && grep -q -e '-p tcp' <<<"$set_rule" \
   && grep -q -e '--dport 443' <<<"$set_rule" \
   && grep -q -e '-j ACCEPT' <<<"$set_rule" \
   && grep -qx -e '-P OUTPUT DROP' <<<"$out_rules"; then
  pass "${desc}: ${set_rule}"
else
  fail "$desc"
  printf '%s\n' "$out_rules" | sed 's/^/  | /'
fi
# The removed host-network rules opened a whole /24 both ways; no rule may name a network
# wider than one address (the embedded-resolver rules are /32).
subnet_rules="$(grep -E -e '-[sd] [0-9.]+/([0-9]|[12][0-9]|3[01])( |$)' \
                  <<<"${out_rules}"$'\n'"${in_rules}" || true)"
if [[ -z "$subnet_rules" ]]; then
  pass "iptables: no host-network (/24) rule in INPUT or OUTPUT"
else
  fail "iptables: no host-network (/24) rule in INPUT or OUTPUT"
  printf '%s\n' "$subnet_rules" | sed 's/^/  | /'
fi

# From the meta fetched above, the box's jq picks a control address from the web/api/git
# ranges plus three .actions addresses that no web/api/git range covers. The control must
# be in the allow set, the others not. Without the meta (quota spent), the set's size is
# checked instead: ~160 entries without .actions (2026-12), while .actions alone is ~5,600.
# shellcheck disable=SC2016 # jq variables, not shell ones
PICK_JQ='def ip2n: split(".") | map(tonumber) | reduce .[] as $o (0; . * 256 + $o);
def v4: map(select(test("^[0-9]+[.][0-9]+[.][0-9]+[.][0-9]+/[0-9]+$")));
def span: split("/") as [$ip, $len] | ($ip | ip2n) as $n
  | pow(2; 32 - ($len | tonumber)) as $sz | (($n / $sz | floor) * $sz) as $lo
  | [$lo, $lo + $sz - 1];
([.web, .api, .git] | map(. // []) | add | v4) as $gh | ($gh | map(span)) as $spans
| [$gh[0] | split("/")[0]]
  + [limit(3; (.actions // []) | v4[] | split("/")[0]
      | select(ip2n as $n | all($spans[]; $n < .[0] or $n > .[1])))]
| join(" ")'
picks=""
if [[ "$meta_code" == 200 ]]; then
  picks="$(sed '$d' <<<"$meta" \
             | docker exec -i -u agent "$CONTAINER" jq -r "$PICK_JQ" 2>/dev/null || true)"
fi
entries="$(as_root /usr/sbin/ipset list allowed-domains -t 2>/dev/null \
             | sed -n 's/^Number of entries: //p' || true)"
read -r control act1 act2 act3 <<<"$picks" || true
desc="ipset: .actions-only addresses are not in the allow set"
if [[ -n "${act3:-}" ]]; then
  found=""
  for a in "$act1" "$act2" "$act3"; do
    msg="$(as_root /usr/sbin/ipset test allowed-domains "$a" 2>&1 || true)"
    case "$msg" in *"is NOT in set"*) ;; *) found="${found} ${a}" ;; esac
  done
  if ! as_root /usr/sbin/ipset test allowed-domains "$control" >/dev/null 2>&1; then
    fail "${desc} (control ${control}, from GitHub web/api/git, is missing from the set)"
  elif [[ -n "$found" ]]; then
    fail "${desc} (in the set:${found})"
  else
    pass "${desc}: ${act1} ${act2} ${act3} (control ${control} is; ${entries:-?} entries)"
  fi
elif [[ "$entries" =~ ^[0-9]+$ ]] && (( entries < 2000 )); then
  pass "${desc}: ${entries} entries, under 2000 (no GitHub meta: HTTP ${meta_code:-none})"
else
  fail "${desc} (GitHub meta unavailable: HTTP ${meta_code:-none}; ${entries:-?} entries)"
fi

# --- toolchains ---------------------------------------------------------------------
echo "==> toolchains"
pinned_claude="$(sed -n 's/^ARG CLAUDE_CODE_VERSION=//p' "${ROOT}/Dockerfile")"
pinned_go="$(sed -n 's/^ARG GO_VERSION=//p' "${ROOT}/Dockerfile")"
# A login shell, as in the tmux session, so the agent's real PATH is what gets tested.
version_of() { as_agent zsh -lc "$1" 2>/dev/null | head -n 1 || true; }
v="$(version_of 'node --version')"
if [[ "$v" == v[0-9]* ]]; then
  pass "node ${v}"
else
  fail "node --version (got: ${v:-nothing})"
fi
v="$(version_of 'cargo --version')"
if [[ "$v" == "cargo "[0-9]* ]]; then
  pass "$v"
else
  fail "cargo --version (got: ${v:-nothing})"
fi
v="$(version_of 'go version')"
if [[ "$v" == "go version go${pinned_go} "* ]]; then
  pass "${v} (pinned ${pinned_go})"
else
  fail "go version is the pinned ${pinned_go} (got: ${v:-nothing})"
fi
v="$(version_of 'claude --version')"
if [[ -n "$pinned_claude" && "${v%% *}" == "$pinned_claude" ]]; then
  pass "claude ${v} (pinned ${pinned_claude})"
else
  fail "claude --version is the pinned ${pinned_claude:-?} (got: ${v:-nothing})"
fi

# --- teardown -----------------------------------------------------------------------
echo "==> teardown"
BOOT_LOG="$(docker logs "$CONTAINER" 2>&1 | tail -n 40 || true)"
cleanup
desc="down --purge removed the box and its home volume"
if ! docker container inspect "$CONTAINER" >/dev/null 2>&1 \
   && ! docker volume inspect "${CONTAINER}-home" >/dev/null 2>&1; then
  pass "$desc"
else
  fail "$desc"
fi

summary
