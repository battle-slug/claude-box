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
gopts=()      # forwarded "git -c push.*/remote.*/branch.*" options from the command
TIMEOUT_BIN="${CB_TIMEOUT_BIN:-/usr/bin/timeout}"
T=(); [[ -x "$TIMEOUT_BIN" ]] && T=("$TIMEOUT_BIN" -k 1 3)
# Every git call the hook makes: bounded, config overrides, fail-CLOSED on a stall.
hgit() {  # $1 = dir, rest = git args
  local dir="$1"; shift
  GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=core.hooksPath GIT_CONFIG_VALUE_0=/dev/null \
  GIT_CONFIG_KEY_1=core.fsmonitor GIT_CONFIG_VALUE_1=false GIT_OPTIONAL_LOCKS=0 \
  ${T[@]+"${T[@]}"} git ${gopts[@]+"${gopts[@]}"} -C "$dir" "$@"
}
# hq VAR DIR ARGS... : VAR=$(hgit DIR ARGS...); a stall decides (fail closed) from the main shell,
# never from inside a $(...) subshell where "exit" would only end the subshell.
hq() {
  local __n="$1" __d="$2" __v __rc; shift 2
  __v="$(hgit "$__d" "$@" 2>/dev/null)"; __rc=$?
  (( __rc == 124 || __rc == 137 )) && decide "git did not answer within 3 s in $__d (hostile .git/config or refs?)"
  printf -v "$__n" '%s' "$__v"; return $__rc
}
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
  hq ref "$dir" symbolic-ref --quiet --short refs/remotes/origin/HEAD || ref=""
  ref="${ref#origin/}"
  # The boot-time name (root-owned /run/claude-box/env) is authoritative; origin/HEAD is agent-writable
  # (git remote set-head / git symbolic-ref). Union the two so a moved origin/HEAD cannot shrink the set.
  if [[ -z "$ref" && -z "${CLAUDE_BOX_DEFAULT_BRANCH:-}" ]]; then
    local idb; hq idb "$dir" config --get init.defaultBranch || idb=""
    printf '%s' "${idb:+$idb }main master"
    return
  fi
  printf '%s' "${CLAUDE_BOX_DEFAULT_BRANCH:-}${CLAUDE_BOX_DEFAULT_BRANCH:+ }${ref}"
}

has_token() { local t; for t in "${tokens[@]}"; do [[ "$t" == "$1" ]] && return 0; done; return 1; }
# Tokenize one simple command (xargs honours '', "" and \ quoting; fails on unbalanced quotes).
tokens=()
tokenize() {
  tokens=()
  local line out dq sq
  # Unbalanced quotes (typically a segment cut at "$(" or a backtick): unparseable on every xargs
  # (GNU xargs fails, BSD xargs silently drops the tail) -> empty tokens -> "could not parse" rule.
  dq="${1//[^\"]/}"; sq="${1//[^\']/}"
  (( ${#dq} % 2 || ${#sq} % 2 )) && return
  out="$(printf '%s' "$1" | xargs -n1 printf '%s\n' 2>/dev/null)" || { tokens=(); return; }
  while IFS= read -r line; do tokens+=("$line"); done <<< "$out"
}

# Skip wrapper programs (and their own flags/values) starting at token index $1; prints the new index.
skip_wrappers() {
  local i=$1 n=${#tokens[@]}
  while (( i < n )); do
    case "${tokens[i]}" in
      '{'|'!'|if|then|do|else|elif|while|until|exec|command|builtin|noglob|nohup|time|env) ((i++)); while (( i < n )) && [[ "${tokens[i]}" == -* || "${tokens[i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do ((i++)); done;;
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

fwd_c() {  # forward only the keys that can change the push destination
  case "$1" in push.*=*|remote.*=*|branch.*=*) gopts+=(-c "$1");; esac
}
# Strip leading VAR=val assignments and known wrappers; drop "git" global options.
# Sets: prog, sub, args (array), gitdir (directory git will act in).
parse_git() {
  local i=0 n=${#tokens[@]} gitenv=0
  gitdir="$cwd"; prog=""
  gopts=()
  while (( i < n )) && [[ "${tokens[i]}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; do
    [[ "${tokens[i]}" == GIT_* ]] && gitenv=1; ((i++)); done
  i="$(skip_wrappers "$i")"
  (( i < n )) || return 1
  prog="${tokens[i]##*/}"; ((i++))
  [[ "$prog" == git ]] || return 1
  (( gitenv )) && decide "git invoked with a GIT_* environment override (cannot resolve where it pushes)"
  while (( i < n )); do
    case "${tokens[i]}" in
      -C) gitdir="${tokens[i+1]:-}"; [[ "$gitdir" = /* ]] || gitdir="$cwd/$gitdir"; ((i+=2));;
      -c) fwd_c "${tokens[i+1]:-}"; ((i+=2));;
      -c?*) fwd_c "${tokens[i]#-c}"; ((i++));;
      --git-dir|--work-tree|--config-env) decide "git invoked with ${tokens[i]} (cannot resolve where it pushes)";;
      --git-dir=*|--work-tree=*|--config-env=*) decide "git invoked with ${tokens[i]%%=*} (cannot resolve where it pushes)";;
      --namespace|--exec-path|--super-prefix|--list-cmds) ((i+=2));;
      --namespace=*|--exec-path=*) ((i++));;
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
  case "$d" in *'$'*|*'`'*|*'*'*|*'?'*|*'['*) decide "git push with a refspec the gate cannot resolve statically ('$1')";; esac
  d="${d#refs/heads/}"; d="${d#heads/}"
  for x in $2; do [[ "$d" == "$x" ]] && return 0; done
  return 1
}
is_default() { dst_is_default "$1" "$2"; }

check_git_push() {
  local def; def="$(default_branch "$gitdir")"
  local cur; hq cur "$gitdir" symbolic-ref --quiet --short HEAD || cur=""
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
  case "$remote" in *'$'*|*'`'*) decide "git push with a remote the gate cannot resolve statically ('$remote')";; esac
  # remote.<r>.push refspecs in .git/config make a bare "git push [<r>]" push whatever they say.
  if (( ${#refspecs[@]} == 0 )) && ! (( all || mirror || tagsonly )); then
    local r="$remote"
    if [[ -z "$r" ]]; then
      hq r "$gitdir" config --get "branch.$cur.pushRemote" || hq r "$gitdir" config --get remote.pushDefault || hq r "$gitdir" config --get "branch.$cur.remote" || r=origin
    fi
    local cfg; hq cfg "$gitdir" config --get-all "remote.$r.push" || cfg=""
    if [[ -n "$cfg" ]]; then while IFS= read -r rs; do [[ -n "$rs" ]] && refspecs+=("$rs"); done <<<"$cfg"; fi
  fi
  (( all || mirror )) && decide "git push --all/--mirror would update '$def'"

  if (( ${#refspecs[@]} == 0 )); then
    (( tagsonly )) && return 0   # "git push --tags" with no refspec pushes tags only
    # bare "git push" / "git push <remote>": where does git send the current branch?
    local pd; hq pd "$gitdir" config --get push.default || pd=simple
    [[ "$pd" == matching ]] && decide "git push with push.default=matching would update '$def'"
    is_default "$cur" "$def" && decide "git push from '$cur' updates the default branch"
    local target; hq target "$gitdir" rev-parse --symbolic-full-name '@{push}' || target=""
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
segments="$(printf '%s' "$cmd" | sed -e 's/&&/\n/g; s/||/\n/g; s/;/\n/g; s/|&/\n/g; s/|/\n/g; s/\$(/ $SUBST\n/g; s/`/ $SUBST\n/g; s/(/\n/g; s/)/\n/g')"
while IFS= read -r seg; do
  [[ -z "${seg// }" ]] && continue
  tokenize "$seg"
  if (( ${#tokens[@]} == 0 )); then
    # unparseable (unbalanced quotes): only escalate if it looks relevant
    case "$seg" in *push*|*merge*|*agent:ready*) decide "could not parse a command that mentions push/merge/agent:ready";; esac
    continue
  fi
  # "cd X" earlier in the same command moves the shell: track it for the following segments
  if [[ "${tokens[0]}" == cd ]]; then
    case "${tokens[1]:-}" in "") cwd="$HOME";; -|*'$'*|*'~'*) decide "cd to a directory the gate cannot resolve ('${tokens[1]}')";; /*) cwd="${tokens[1]}";; *) cwd="$cwd/${tokens[1]}";; esac
    continue
  fi
  if parse_git; then
    [[ "$sub" == push ]] && check_git_push
  elif [[ "$prog" != gh ]]; then
    # git+push (or gh+merge/api) present as separate tokens but not parsed as the program
    # ({ ... }, xargs, unknown wrappers): escalate rather than guess.
    if has_token git && has_token push; then decide "git push behind a wrapper the gate does not parse"; fi
    if has_token gh && { has_token merge || has_token api; }; then decide "gh merge/api call behind a wrapper the gate does not parse"; fi
  fi
  check_gh
done <<< "$segments"
exit 0
