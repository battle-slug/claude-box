#!/bin/bash
# bash 3.2 test harness for the Phase 4 launcher helpers (no docker daemon needed:
# `docker` is stubbed below with a function that replays a canned log).
set -euo pipefail

c_red=$'\033[1;31m'; c_off=$'\033[0m'
err() { printf '[claude-box] ERROR: %s\n' "$*" >&2; }
die() { err "$*"; exit 1; }

SCHEMA=2
IMAGE=claude-box:latest
SECRETS_DIR="${SECRETS_DIR:-/nonexistent}"
PROJECT_ROOT="${PROJECT_ROOT:-$(cd "$(dirname "$0")/../../../.." && pwd)}"

# ---------------------------------------------------------------------------
# _check_schema image|container <ref>
#   Reads LABEL claude-box.schema from the image or container config. Anything
#   other than "$SCHEMA" (empty, "<no value>", an older number, inspect failure)
#   is a mismatch. Containers inherit image labels, so the container check also
#   covers "old image, new launcher".
# ---------------------------------------------------------------------------
_check_schema() {
  local kind="$1" ref="$2" got
  got="$(docker inspect --type "$kind" -f '{{index .Config.Labels "claude-box.schema"}}' "$ref" 2>/dev/null || true)"
  [[ "$got" == "$SCHEMA" ]] && return 0
  case "$kind" in
    image)     die "image ${ref} predates this launcher (schema '${got:-none}', need ${SCHEMA}) — run: claude-box build" ;;
    container) die "container ${ref} predates this launcher (schema '${got:-none}', need ${SCHEMA}) — run: claude-box down <repo> && claude-box up <repo>" ;;
  esac
}

# ---------------------------------------------------------------------------
# _workdir <container>  — from the container label set at `up`
# ---------------------------------------------------------------------------
_workdir() {
  local wd
  wd="$(docker inspect --type container -f '{{index .Config.Labels "claude-box.workdir"}}' "$1" 2>/dev/null || true)"
  case "$wd" in /workspace/*) printf '%s' "$wd" ;; *) die "no claude-box.workdir label on $1 (predates this launcher?)" ;; esac
}

# ---------------------------------------------------------------------------
# _boot_logs <container>
#   stdout-only log lines of the CURRENT boot. stderr is excluded on purpose:
#   docker keeps stdout and stderr as separate streams and does not guarantee
#   their relative order, so the report block must be written to stdout only
#   (and BOOT FAILED / die lines go to stderr, matched separately).
#   --since StartedAt drops blocks from earlier boots of the same container
#   (json-file logs survive `docker restart`).
# ---------------------------------------------------------------------------
_boot_logs() {
  local since
  since="$(docker inspect --type container -f '{{.State.StartedAt}}' "$1" 2>/dev/null || true)"
  if [[ -n "$since" && "$since" != 0001-01-01* ]]; then
    docker logs --since "$since" "$1" 2>/dev/null
  else
    docker logs "$1" 2>/dev/null
  fi
}

# ---------------------------------------------------------------------------
# _report_block <container> <name>
#   Prints the LAST block delimited by
#     --- claude-box <name> ---   ...   --- end <name> ---
#   (markers on their own line, no [entrypoint] prefix). Prints nothing (rc 1)
#   when no complete block exists. awk keeps only the last complete block.
# ---------------------------------------------------------------------------
_report_block() {
  local c="$1" name="$2" out
  out="$(_boot_logs "$c" | awk -v b="--- claude-box ${name} ---" -v e="--- end ${name} ---" '
    $0 == b { buf = ""; inblk = 1; next }
    $0 == e && inblk { last = buf; inblk = 0; next }
    inblk { buf = buf $0 "\n" }
    END { printf "%s", last }')"
  [[ -n "$out" ]] || return 1
  printf '%s\n' "$out"
}

# attention tier = lines of the report block that start with "ATTENTION " (tier prefix
# written by the entrypoint; INFO lines are the other tier).
_attention() { _report_block "$1" report | grep '^ATTENTION ' || true; }

# ---------------------------------------------------------------------------
# _wait_boot <container> [timeout]
#   rc 0: boot complete; rc 2: BOOT FAILED seen or container exited; rc 3: timeout
# ---------------------------------------------------------------------------
_wait_boot() {
  local c="$1" limit="${2:-120}" waited=0 all
  while [[ "$waited" -lt "$limit" ]]; do
    all="$(docker logs "$c" 2>&1 || true)"            # both streams: markers are single lines
    if printf '%s\n' "$all" | grep -q '^--- claude-box boot complete ---$'; then return 0; fi
    if printf '%s\n' "$all" | grep -q '^BOOT FAILED'; then return 2; fi
    if ! container_running "$c"; then return 2; fi
    sleep 1; waited=$((waited + 1))
  done
  return 3
}

# ---------------------------------------------------------------------------
# _host_git_identity  — sets CB_GIT_NAME / CB_GIT_EMAIL or dies (D16)
#   Precedence: secrets/owner/gitconfig [user] > host global. `git config --global`
#   works outside any repository (reads ~/.gitconfig + ~/.config/git/config only;
#   includeIf "gitdir:" sections do NOT match there — hence the overlay fallback).
#   `--get` exits 1 when the key is unset, 128 on a malformed file.
# ---------------------------------------------------------------------------
_host_git_identity() {
  local ov="${SECRETS_DIR}/owner/gitconfig" name="" email=""
  if [[ -r "$ov" ]]; then
    name="$(git config -f "$ov" --get user.name 2>/dev/null || true)"
    email="$(git config -f "$ov" --get user.email 2>/dev/null || true)"
  fi
  [[ -n "$name" ]]  || name="$(git config --global --get user.name 2>/dev/null || true)"
  [[ -n "$email" ]] || email="$(git config --global --get user.email 2>/dev/null || true)"
  if [[ -z "$name" || -z "$email" ]]; then
    die "no git identity for the box: set user.name and user.email with 'git config --global' on the host, or in ${ov} ([user] section) — commits in the box carry this identity"
  fi
  CB_GIT_NAME="$name"; CB_GIT_EMAIL="$email"
}

# ---------------------------------------------------------------------------
# _claude_credential_args  — D10. Mount each file that EXISTS (empty is valid = /login mode).
# ---------------------------------------------------------------------------
_claude_credential_args() {
  local f any=0
  for f in oauth_token anthropic_key; do
    if [[ -e "${SECRETS_DIR}/${f}" ]]; then
      [[ -r "${SECRETS_DIR}/${f}" ]] || die "${SECRETS_DIR}/${f} exists but is not readable"
      printf -- '-v\n%s\n' "${SECRETS_DIR}/${f}:/run/secrets/${f}:ro"
      [[ -s "${SECRETS_DIR}/${f}" ]] && any=1
    fi
  done
  [[ "$any" == 1 ]] || printf '[claude-box] no Claude credential file — the box uses /login\n' >&2
}

# ---------------------------------------------------------------------------
# network helpers
# ---------------------------------------------------------------------------
_net_prepare() {           # creates or reuses claude-box-<key>-net; dies on an unlabelled clash
  local net="$1" key="$2" lbl n
  if docker network inspect "$net" >/dev/null 2>&1; then
    lbl="$(docker network inspect -f '{{index .Labels "claude-box.key"}}' "$net" 2>/dev/null || true)"   # networks: .Labels, not .Config.Labels
    [[ "$lbl" == "$key" ]] || die "network ${net} exists but was not created by claude-box (label claude-box.key='${lbl}') — remove it by hand or pick --name"
    n="$(docker network inspect -f '{{len .Containers}}' "$net" 2>/dev/null || echo 1)"
    [[ "$n" == 0 ]] || die "network ${net} still has ${n} attached container(s) — 'docker network inspect ${net}'"
    return 0                                              # labelled orphan from an interrupted up: reuse
  fi
  docker network create --driver bridge --label claude-box=1 --label "claude-box.key=${key}" "$net" >/dev/null \
    || die "docker network create ${net} failed (address pool exhausted? 'docker network prune' removes unused networks)"
}

_net_remove() {            # after docker rm -f -v: endpoint release can lag → short retry
  local net="$1" i
  for i in 1 2 3 4 5; do
    docker network rm "$net" >/dev/null 2>&1 && return 0
    docker network inspect "$net" >/dev/null 2>&1 || return 0   # already gone
    sleep 1
  done
  err "could not remove network ${net} (still has active endpoints?) — 'docker network inspect ${net}'"
  return 1
}

# ===========================================================================
# tests (docker stubbed)
# ===========================================================================
container_running() { return 0; }
docker() {
  case "$1 $2" in
    "inspect --type")
      case "$*" in
        *claude-box.schema*old*) printf '<no value>\n' ;;
        *claude-box.schema*)     printf '2\n' ;;
        *claude-box.workdir*)    printf '/workspace/myrepo\n' ;;
        *StartedAt*)             printf '2026-10-05T10:00:00.123456789Z\n' ;;
      esac ;;
    "logs --since"|"logs "*)
      cat <<'LOG'
[entrypoint] applying egress firewall
--- claude-box report ---
ATTENTION stale from a previous boot
--- end report ---
[entrypoint] boot 2
--- claude-box report ---
ATTENTION MIGRATED ~/.claude/settings.json keys: hooks
ATTENTION foreign executable: ~/go/bin/bash
INFO user skill: ~/.claude/skills/foo
--- end report ---
[entrypoint] cloning
--- claude-box repo-config ---
WARN repo config: .claude/settings.json has apiKeyHelper
--- end repo-config ---
--- claude-box boot complete ---
LOG
      ;;
    *) return 1 ;;
  esac
}

echo "== schema ok";  _check_schema image claude-box:latest && echo ok
echo "== schema old"; ( _check_schema container old ) || echo "died as expected"
echo "== workdir: $(_workdir c)"
echo "== report (last block only)"; _report_block c report
echo "== repo-config"; _report_block c repo-config
echo "== attention"; _attention c
echo "== missing block rc"; _report_block c nope || echo "rc=$?"
echo "== wait"; _wait_boot c 3; echo "rc=$?"
echo "== identity"; _host_git_identity; echo "$CB_GIT_NAME <$CB_GIT_EMAIL>"
echo "== creds"; SECRETS_DIR="$PROJECT_ROOT/secrets" _claude_credential_args
