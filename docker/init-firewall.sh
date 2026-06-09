#!/usr/bin/env bash
#
# init-firewall.sh — default-deny egress allowlist for the claude-box sandbox.
#
# Runs as ROOT and requires CAP_NET_ADMIN + CAP_NET_RAW. The container is started with
# --cap-drop=ALL --cap-add=NET_ADMIN --cap-add=NET_RAW, so even root holds only those two
# capabilities. After this script installs the rules, the entrypoint drops to the
# unprivileged 'agent' user (no NET_ADMIN), which cannot modify the rules — but the rules
# live in the kernel network namespace and keep filtering for every process.
#
# FAIL-CLOSED: the script verifies, after setup, that a non-allowlisted host is blocked and
# an allowlisted host is reachable. If either assertion fails it exits non-zero, so the
# container never runs in an unprotected state.
#
# Forked & extended from anthropics/claude-code/.devcontainer/init-firewall.sh.
# Plan: docs/plans/2026-06-08-001-...-plan.md (Component 2). MUST use bridge networking,
# never --network=host (host-net iptables rules apply VM-wide on Docker Desktop).
set -euo pipefail

IPSET_NAME="allowed-domains"

# Domains resolved to A records and added to the allow set. These cover the hosts that
# GitHub's published meta CIDRs do NOT fully account for (raw/objects/codeload CDN, LFS)
# plus Anthropic API and the package registries.
ALLOWED_DOMAINS=(
  "api.anthropic.com"
  "registry.npmjs.org"
  "pypi.org"
  "files.pythonhosted.org"
  "raw.githubusercontent.com"
  "objects.githubusercontent.com"
  "codeload.github.com"
  # Go module proxy + checksum db
  "proxy.golang.org"
  "sum.golang.org"
  # Rust crates (sparse index + crate downloads)
  "index.crates.io"
  "static.crates.io"
  "crates.io"
)
# Optional runtime extension: EXTRA_ALLOWED_DOMAINS="host1 host2,host3"
if [[ -n "${EXTRA_ALLOWED_DOMAINS:-}" ]]; then
  IFS=', ' read -r -a _extra <<<"${EXTRA_ALLOWED_DOMAINS}"
  ALLOWED_DOMAINS+=("${_extra[@]}")
fi

log() { printf '[firewall] %s\n' "$*"; }
die() { printf '[firewall] ERROR: %s\n' "$*" >&2; exit 1; }

command -v iptables >/dev/null || die "iptables not found"
command -v ipset    >/dev/null || die "ipset not found"

# --- 1. Reset the filter table (leave nat untouched: Docker's embedded DNS at
#         127.0.0.11 lives there and we must not break in-container resolution) -------
log "flushing filter rules"
iptables -F INPUT; iptables -F OUTPUT; iptables -F FORWARD
ipset destroy "${IPSET_NAME}" 2>/dev/null || true

# Keep default policies ACCEPT for now so DNS + GitHub-meta fetch work while we populate
# the allow set; we flip to DROP only after the set is built.
iptables -P INPUT  ACCEPT
iptables -P OUTPUT ACCEPT
iptables -P FORWARD ACCEPT

# --- 2. Build the allow set ---------------------------------------------------------
log "creating ipset ${IPSET_NAME}"
ipset create "${IPSET_NAME}" hash:net family inet

log "fetching GitHub IP ranges from api.github.com/meta"
gh_meta="$(curl -fsSL --max-time 20 https://api.github.com/meta)" \
  || die "failed to fetch GitHub meta"
echo "${gh_meta}" | jq -e '.web and .api and .git' >/dev/null \
  || die "GitHub meta missing expected sections (.web/.api/.git)"

mapfile -t gh_cidrs < <(
  echo "${gh_meta}" | jq -r '(.web + .api + .git + .actions)[]' \
    | grep -E '^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]+$' || true
)
log "adding ${#gh_cidrs[@]} GitHub IPv4 CIDRs"
for cidr in "${gh_cidrs[@]}"; do
  ipset add "${IPSET_NAME}" "${cidr}" 2>/dev/null || true
done

for domain in "${ALLOWED_DOMAINS[@]}"; do
  mapfile -t ips < <(
    dig +short +time=5 +tries=2 A "${domain}" 2>/dev/null \
      | grep -E '^([0-9]{1,3}\.){3}[0-9]{1,3}$' || true
  )
  if [[ "${#ips[@]}" -eq 0 ]]; then
    log "WARN: no A records resolved for ${domain}"
    continue
  fi
  log "adding ${#ips[@]} IP(s) for ${domain}"
  for ip in "${ips[@]}"; do
    ipset add "${IPSET_NAME}" "${ip}" 2>/dev/null || true
  done
done

# --- 3. Determine the host/Docker network so the host can reach the container -------
host_gw="$(ip route 2>/dev/null | awk '/^default/ {print $3; exit}')"
if [[ -n "${host_gw}" ]]; then
  host_net="$(echo "${host_gw}" | sed -E 's/\.[0-9]+$/.0\/24/')"
  log "host network: ${host_net}"
fi

# --- 4. Install the lock-down rules, then flip default policy to DROP ----------------
log "installing allow rules"
# loopback
iptables -A INPUT  -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT
# established/related (covers DNS responses, TCP return traffic)
iptables -A INPUT  -m state --state ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
# DNS (Docker embedded resolver + general)
iptables -A OUTPUT -d 127.0.0.11 -j ACCEPT
iptables -A INPUT  -s 127.0.0.11 -j ACCEPT
iptables -A OUTPUT -p udp --dport 53 -j ACCEPT
iptables -A OUTPUT -p tcp --dport 53 -j ACCEPT
# host network (e.g. so `docker exec`/host tooling can reach us)
if [[ -n "${host_gw:-}" ]]; then
  iptables -A INPUT  -s "${host_net}" -j ACCEPT
  iptables -A OUTPUT -d "${host_net}" -j ACCEPT
fi
# the allowlist itself
iptables -A OUTPUT -m set --match-set "${IPSET_NAME}" dst -j ACCEPT

log "setting default DROP policy"
iptables -P INPUT  DROP
iptables -P FORWARD DROP
iptables -P OUTPUT DROP
# Explicit REJECT last so denied egress fails fast instead of hanging (needs NET_RAW).
iptables -A OUTPUT -j REJECT --reject-with icmp-admin-prohibited

# --- 5. Block all IPv6 egress (we only allowlist IPv4; deny v6 entirely) ------------
if command -v ip6tables >/dev/null 2>&1; then
  log "blocking IPv6 egress"
  ip6tables -F 2>/dev/null || true
  ip6tables -P INPUT  DROP 2>/dev/null || true
  ip6tables -P OUTPUT DROP 2>/dev/null || true
  ip6tables -P FORWARD DROP 2>/dev/null || true
  ip6tables -A INPUT  -i lo -j ACCEPT 2>/dev/null || true
  ip6tables -A OUTPUT -o lo -j ACCEPT 2>/dev/null || true
  # REJECT (not just policy DROP) so IPv6 attempts fail FAST and tools fall back to IPv4
  # immediately instead of hanging — otherwise gh/git can stall on AAAA addresses.
  ip6tables -A OUTPUT -j REJECT 2>/dev/null || true
fi

# --- 6. Fail-closed verification ----------------------------------------------------
log "verifying firewall (expect example.com BLOCKED, api.github.com ALLOWED)"
if curl -fsS --max-time 8 https://example.com >/dev/null 2>&1; then
  die "VERIFY FAILED: example.com is reachable but should be blocked"
fi
if ! curl -fsS --max-time 8 https://api.github.com/zen >/dev/null 2>&1; then
  die "VERIFY FAILED: api.github.com is unreachable but should be allowed"
fi
log "firewall active and verified"
