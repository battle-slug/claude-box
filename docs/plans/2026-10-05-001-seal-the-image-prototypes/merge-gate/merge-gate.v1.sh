#!/bin/bash
# merge-gate.sh — managed PreToolUse hook for the Bash tool (prototype for R5b).
# Reads the hook JSON on stdin; prints a hookSpecificOutput decision when a
# command would merge a PR or update the repository's default branch.
# Decision: "ask" in interactive sessions, "deny" when CLAUDE_BOX_HEADLESS=1.
# Exit 0 with no output = no opinion (normal permission flow applies).
set -u
PATH=/usr/local/bin:/usr/bin:/bin

input="$(cat)"
tool="$(printf '%s' "$input" | jq -r '.tool_name // empty')"
[[ "$tool" == "Bash" ]] || exit 0
cmd="$(printf '%s' "$input" | jq -r '.tool_input.command // empty')"
cwd="$(printf '%s' "$input" | jq -r '.cwd // empty')"
[[ -n "$cmd" ]] || exit 0

# Fast path: nothing we care about.
case "$cmd" in
  *push*|*merge*|*agent:ready*|*"gh api"*|*"gh "*api*) ;;
  *) exit 0 ;;
esac

reason=""
decide() {  # $1 = reason
  reason="$1"
  if [[ "${CLAUDE_BOX_HEADLESS:-0}" == "1" ]]; then dec=deny; else dec=ask; fi
  jq -cn --arg d "$dec" --arg r "$reason" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'
  exit 0
}

# Resolve the default branch for the repo at $1 (a directory). Prints "main" etc.
default_branch() {
  local dir="$1" ref
  ref="$(git -C "$dir" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null)" || ref=""
  if [[ -z "$ref" ]]; then
    # origin/HEAD absent (clone made while the remote was empty, or deleted): no local
    # source of truth. Treat a candidate set as "default": init.defaultBranch, main, master.
    local idb; idb="$(git -C "$dir" config --get init.defaultBranch 2>/dev/null || true)"
    printf '%s' "${idb:+$idb }main master"
    return
  fi
  printf '%s' "${ref#origin/}"
}

# Tokenize one simple command (xargs honours '', "" and \ quoting; fails on unbalanced quotes).
tokens=()
tokenize() {
  tokens=()
  local line out
  out="$(printf '%s' "$1" | xargs -n1 printf '%s\n' 2>/dev/null)" || { tokens=(); return; }
  while IFS= read -r line; do tokens+=("$line"); done <<< "$out"
}

# Skip wrapper programs (and their own flags/values) starting at token index $1; prints the new index.
skip_wrappers() {
  local i=$1 n=${#tokens[@]}
  while (( i < n )); do
    case "${tokens[i]}" in
      command|builtin|noglob|nohup|time|env) ((i++)); while (( i < n )) && [[ "${tokens[i]}" == -* || "${tokens[i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do ((i++)); done;;
      nice|stdbuf|timeout)
        ((i++))
        while (( i < n )); do
          case "${tokens[i]}" in
            -s|-k|--signal|--kill-after|-n|--adjustment|-i|-o|-e) ((i+=2));;
            -*) ((i++));;
            *) if [[ "${tokens[i]}" =~ ^[0-9.]+[smhd]?$ ]]; then ((i++)); else break; fi;;
          esac
        done;;
      *) break;;
    esac
  done
  printf '%s' "$i"
}

# Strip leading VAR=val assignments and known wrappers; drop "git" global options.
# Sets: prog, sub, args (array), gitdir (directory git will act in).
parse_git() {
  local i=0 n=${#tokens[@]}
  gitdir="$cwd"
  while (( i < n )) && [[ "${tokens[i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do ((i++)); done
  i="$(skip_wrappers "$i")"
  (( i < n )) || return 1
  prog="${tokens[i]##*/}"; ((i++))
  [[ "$prog" == git ]] || return 1
  while (( i < n )); do
    case "${tokens[i]}" in
      -C) gitdir="${tokens[i+1]:-}"; [[ "$gitdir" = /* ]] || gitdir="$cwd/$gitdir"; ((i+=2));;
      -c|--git-dir|--work-tree|--namespace|--exec-path|--super-prefix|--config-env|--list-cmds) ((i+=2));;
      --git-dir=*|--work-tree=*|--namespace=*|--exec-path=*|--config-env=*|-c?*) ((i++));;
      --no-pager|-p|--paginate|-P|--bare|--no-replace-objects|--literal-pathspecs|--glob-pathspecs|--noglob-pathspecs|--icase-pathspecs|--no-optional-locks) ((i++));;
      -*) ((i++));;   # unknown global flag: skip
      *) break;;
    esac
  done
  (( i < n )) || return 1
  sub="${tokens[i]}"; ((i++))
  args=("${tokens[@]:i}")
  return 0
}

# Does a refspec destination name the default branch?
dst_is_default() {  # $1 = dst (may be "", "main", "refs/heads/main", "+main"); $2 = default name(s)
  local d="${1#+}" x
  d="${d#refs/heads/}"
  for x in $2; do [[ "$d" == "$x" ]] && return 0; done
  return 1
}
is_default() { dst_is_default "$1" "$2"; }

check_git_push() {
  local def; def="$(default_branch "$gitdir")"
  local cur; cur="$(git -C "$gitdir" symbolic-ref --quiet --short HEAD 2>/dev/null || echo "")"
  local remote="" refspecs=() force=0 lease="" delete=0 all=0 mirror=0 tagsonly=0 i=0 n=${#args[@]} a
  while (( i < n )); do
    a="${args[i]}"
    case "$a" in
      --) ((i++)); refspecs+=("${args[@]:i}"); break;;
      -f|--force) force=1; ((i++));;
      --force-with-lease) lease="(all)"; ((i++));;
      --force-with-lease=*) lease="${a#--force-with-lease=}"; ((i++));;
      -d|--delete) delete=1; ((i++));;
      --all|--branches) all=1; ((i++));;
      --tags) tagsonly=1; ((i++));;
      --mirror) mirror=1; ((i++));;
      --repo|--receive-pack|--exec|-o|--push-option|--recurse-submodules|--signed) ((i+=2));;
      --repo=*|--receive-pack=*|--exec=*|-o?*|--push-option=*|--recurse-submodules=*|--signed=*|--force-if-includes|-u|--set-upstream|--follow-tags|-n|--dry-run|-q|--quiet|-v|--verbose|--porcelain|--prune|--no-verify|--atomic|-4|-6|--ipv4|--ipv6|--thin|--no-thin|--progress|--no-progress) ((i++));;
      -*) ((i++));;      # unknown flag: assume no value
      *) if [[ -z "$remote" ]]; then remote="$a"; else refspecs+=("$a"); fi; ((i++));;
    esac
  done
  (( all || mirror )) && decide "git push --all/--mirror would update '$def'"

  if (( ${#refspecs[@]} == 0 )); then
    (( tagsonly )) && return 0   # "git push --tags" with no refspec pushes tags only
    # bare "git push" / "git push <remote>": where does git send the current branch?
    local pd; pd="$(git -C "$gitdir" config --get push.default 2>/dev/null || echo simple)"
    [[ "$pd" == matching ]] && decide "git push with push.default=matching would update '$def'"
    is_default "$cur" "$def" && decide "git push from '$cur' updates the default branch"
    local target; target="$(git -C "$gitdir" rev-parse --symbolic-full-name '@{push}' 2>/dev/null || echo "")"
    [[ "$target" == refs/remotes/* ]] && is_default "${target#refs/remotes/*/}" "$def" && decide "git push from '$cur' targets $target (default branch)"
    return 0
  fi
  for r in "${refspecs[@]}"; do
    local src dst
    if (( delete )); then dst="$r"; src=""
    elif [[ "$r" == *:* ]]; then src="${r%%:*}"; dst="${r#*:}"
    else src="$r"; dst="$r"; fi
    [[ "${src#+}" == HEAD && "$r" != *:* ]] && dst="$cur"       # git push origin HEAD
    [[ "$r" == *:* && "$dst" == "" ]] && dst="$src"              # defensive
    if dst_is_default "$dst" "$def"; then
      local how="push"; (( force )) && how="force push"; [[ "$r" == +* ]] && how="force push"
      (( delete )) && how="delete"; [[ "$r" == :* ]] && how="delete"
      [[ -n "$lease" ]] && how="push --force-with-lease"
      decide "git $how to default branch '$def' (refspec '$r')"
    fi
  done
  return 0
}

check_gh() {
  local i=0 n=${#tokens[@]}
  while (( i < n )) && [[ "${tokens[i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do ((i++)); done
  i="$(skip_wrappers "$i")"
  (( i < n )) || return 0
  [[ "${tokens[i]##*/}" == gh ]] || return 0; ((i++))
  local rest=("${tokens[@]:i}") words=() t k=0 m
  m=${#rest[@]}
  while (( k < m )); do
    t="${rest[k]}"
    case "$t" in
      -R|--repo) ((k+=2));;           # global flag with a value
      -*) ((k++));;
      *) words+=("$t"); ((k++));;
    esac
  done
  # words = positional tokens with flags and -R/--repo values removed
  if [[ "${words[0]:-}" == pr && "${words[1]:-}" == merge ]]; then decide "gh pr merge merges a pull request"; fi
  # applying agent:ready: issue/pr edit --add-label, issue/pr create --label/-l
  if [[ "${words[0]:-}" == issue || "${words[0]:-}" == pr ]] && [[ "${words[1]:-}" == edit || "${words[1]:-}" == create ]]; then
    k=0
    while (( k < m )); do
      t="${rest[k]}"
      case "$t" in
        --add-label|--label|-l) [[ "${rest[k+1]:-}" == *agent:ready* ]] && decide "applying the agent:ready label is a human triage action"; ((k+=2));;
        --add-label=*agent:ready*|--label=*agent:ready*) decide "applying the agent:ready label is a human triage action";;
        *) ((k++));;
      esac
    done
  fi
  if [[ "${words[0]:-}" == api ]]; then
    local joined="${rest[*]}"
    case "$joined" in
      *pulls/*/merge*|*"/merges"*|*mergePullRequest*|*enablePullRequestAutoMerge*|*mergeBranch*) decide "gh api call that merges";;
    esac
    case "$joined" in
      *agent:ready*) decide "gh api call that applies the agent:ready label";;
    esac
    # direct ref update of the default branch (PATCH/DELETE git/refs/heads/<def>)
    local def; def="$(default_branch "$cwd")"
    local x; for x in $def; do case "$joined" in *"git/refs/heads/$x"*|*"git/refs/heads%2F$x"*) decide "gh api call that updates refs/heads/$x directly";; esac; done
  fi
  return 0
}

# Split the command into simple commands on shell operators (quote-blind; false positives lean to 'ask').
segments="$(printf '%s' "$cmd" | sed -e 's/&&/\n/g; s/||/\n/g; s/;/\n/g; s/|&/\n/g; s/|/\n/g; s/\$(/\n/g; s/`/\n/g; s/(/\n/g; s/)/\n/g')"
while IFS= read -r seg; do
  [[ -z "${seg// }" ]] && continue
  tokenize "$seg"
  if (( ${#tokens[@]} == 0 )); then
    # unparseable (unbalanced quotes): only escalate if it looks relevant
    case "$seg" in *push*|*merge*|*agent:ready*) decide "could not parse a command that mentions push/merge/agent:ready";; esac
    continue
  fi
  if parse_git; then
    [[ "$sub" == push ]] && check_git_push
  fi
  check_gh
done <<< "$segments"
exit 0
