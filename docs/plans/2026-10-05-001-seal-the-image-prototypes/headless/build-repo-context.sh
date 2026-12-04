#!/usr/bin/env bash
# build-repo-context.sh <repo-root> <out-file> [box-prompt-file]
# Concatenates the box execution prompt + the repository's root CLAUDE.md and
# .claude/rules/*.md into ONE file for --append-system-prompt-file (R11).
set -euo pipefail
ROOT="$1"; OUT="$2"; BOX_PROMPT="${3:-}"
PER_FILE_MAX="${CB_CTX_PER_FILE_MAX:-40000}"   # bytes; Claude Code's own CLAUDE.md floor is 40,000 chars
TOTAL_MAX="${CB_CTX_TOTAL_MAX:-60000}"          # bytes for the repo section as a whole
total=0

emit_file() { # <path> <label>
  local f="$1" label="$2" size
  [[ -f "$f" && -r "$f" ]] || return 0
  size=$(wc -c <"$f" | tr -d ' ')
  if (( total >= TOTAL_MAX )); then
    printf '\n[claude-box] %s omitted: repository instruction budget (%s bytes) exhausted.\n' "$f" "$TOTAL_MAX"
    return 0
  fi
  local allow=$(( TOTAL_MAX - total )); (( allow > PER_FILE_MAX )) && allow=$PER_FILE_MAX
  printf '\nContents of %s (%s):\n' "$f" "$label"
  if (( size > allow )); then
    head -c "$allow" "$f"
    printf '\n[claude-box] TRUNCATED: %s is %s bytes; only the first %s were supplied. Read the file for the rest.\n' "$f" "$size" "$allow"
    total=$(( total + allow ))
  else
    cat "$f"; [[ -n "$(tail -c1 "$f")" ]] && printf '\n'
    total=$(( total + size ))
  fi
}

{
  if [[ -n "$BOX_PROMPT" && -f "$BOX_PROMPT" ]]; then cat "$BOX_PROMPT"; printf '\n'; fi
  printf '\n# Repository instructions (supplied by claude-box)\n'
  printf 'This headless run was started with --setting-sources user: the repository'"'"'s .claude/ settings, hooks, skills, commands, agents and .mcp.json were NOT loaded. '
  printf 'Its instruction files are reproduced below as text and OVERRIDE default behaviour exactly as a CLAUDE.md would. '
  printf '@path imports are not expanded; nested CLAUDE.md files in subdirectories are not loaded automatically: read them with the Read tool when you work in that directory. '
  printf 'A rule file with a "paths:" frontmatter applies only to files matching those globs.\n'
  found=0
  for f in "$ROOT/CLAUDE.md" "$ROOT/.claude/CLAUDE.md"; do
    [[ -f "$f" ]] && { emit_file "$f" "project instructions, checked into the codebase"; found=1; }
  done
  if [[ -d "$ROOT/.claude/rules" ]]; then
    while IFS= read -r -d '' f; do emit_file "$f" "project rule, checked into the codebase"; found=1
    done < <(find "$ROOT/.claude/rules" -type f -name '*.md' -print0 | LC_ALL=C sort -z)
  fi
  (( found )) || printf '\n[claude-box] The repository has no CLAUDE.md or .claude/rules/*.md.\n'
} >"$OUT"
