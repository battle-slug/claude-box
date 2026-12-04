#!/bin/bash
# Agent-stage fragment (R8/R9/D8/D15): remove set, migrate set, settings rewrite with
# preference carry-forward, plugin-record rewrite, stamp pruning.  Pinned to Claude Code 2.1.221.
# Every binary absolute; GNU coreutils (Debian bookworm) assumed: mv -T, rm --one-file-system,
# find -printf, head -n -N.  jq 1.6 (bookworm) compatible: no pick/ltrimstr/IN.
set -euo pipefail

log() { printf '[entrypoint] %s\n' "$*"; }

HOME=/home/agent
CC="$HOME/.claude"
NEW_SETTINGS=/run/claude-box/settings.json            # base ⊕ overlay, written by the root stage
OVERLAY_PUB=/run/claude-box/settings.overlay.json     # the overlay alone ({} when absent/invalid), root stage
SEED=/opt/claude-seed
STAMP="$(/bin/date -u +%Y%m%dT%H%M%SZ)"
KEEP_ROOT="$HOME/.claude-box-migrated"
KEEP="$KEEP_ROOT/$STAMP"
KEEP_STAMPS=5

# Preference allowlist for 2.1.221 — every key the binary writes into ~/.claude/settings.json
# through xi("userSettings",{<key>:…}) / ZD("<key>",…) that is not policy, plus the tMt list the
# once-per-config-dir migration copies from .claude.json (theme … agentPushNotifEnabled), plus
# modelSettings for the ≥2.1.251 pin bump.  Policy keys are deliberately absent:
# permissions, skipDangerousModePermissionPrompt, skipAutoPermissionPrompt, env, xaaIdp,
# enabledPlugins, extraKnownMarketplaces, hooks, statusLine, apiKeyHelper, mcpServers, …
PREF_KEYS='[
  "model","effortLevel","modelSettings","fastMode","advisorModel","language",
  "alwaysThinkingEnabled","autoCompactWindow","autoMemoryEnabled","autoDreamEnabled",
  "askUserQuestionTimeout","pluginConfigs","switchModelsOnFlag","promptSuggestionEnabled",
  "awaySummaryEnabled","precomputeCompactionEnabled","syntaxHighlightingDisabled",
  "useAutoModeDuringPlan","enableWorkflows","workflowKeywordTriggerEnabled","enableArtifact",
  "disableArtifact","feedbackDrafts","skipWorkflowUsageWarning","tui","voiceEnabled",
  "worktree","remote","autoUpdatesChannel","minimumVersion","cleanupPeriodDays",
  "theme","editorMode","verbose","preferredNotifChannel","autoCompactEnabled","autoScrollEnabled",
  "fileCheckpointingEnabled","showTurnDuration","showMessageTimestamps","terminalProgressBarEnabled",
  "todoFeatureEnabled","teammateMode","remoteControlAtStartup","autoUploadSessions",
  "inputNeededNotifEnabled","agentPushNotifEnabled",
  "spinnerTipsEnabled","prefersReducedMotion","outputStyle","defaultView","viewMode"
]'

# --- helpers -------------------------------------------------------------------------------
# A directory the agent stage writes under must be a real directory, not a symlink the agent
# planted (rm/mv/mkdir follow symlinks in the path PREFIX; --one-file-system does not help there).
real_dir() {                       # real_dir <path>  — ensure non-symlink dir, else move it to the stamp
  local d="$1"
  if [[ -L "$d" || ( -e "$d" && ! -d "$d" ) ]]; then
    /usr/bin/mkdir -p "$KEEP"
    /bin/mv -T -- "$d" "$KEEP/${d#"$HOME"/}"
    log "MIGRATED ${d/#$HOME/\~} was not a directory (moved to $KEEP/${d#"$HOME"/})"
  fi
  /usr/bin/install -d -m 0755 "$d"
}
migrate_entry() {                  # migrate_entry <abs path>  — mv the directory entry (file, dir or symlink)
  local p="$1"
  [[ -e "$p" || -L "$p" ]] || return 0
  /usr/bin/mkdir -p "$KEEP/$(/usr/bin/dirname "${p#"$HOME"/}")"
  /bin/mv -T -- "$p" "$KEEP/${p#"$HOME"/}"
  log "MIGRATED ${p/#$HOME/\~} -> $KEEP/${p#"$HOME"/}"
}
atomic_write() {                   # atomic_write <dest> <mode>  — stdin -> temp in the same dir -> mv -T
  local dest="$1" mode="$2" tmp
  tmp="$(/usr/bin/mktemp "$(/usr/bin/dirname "$dest")/.cb.XXXXXXXX")"
  /bin/cat > "$tmp"
  /bin/chmod "$mode" "$tmp"
  /bin/mv -T -- "$tmp" "$dest"    # rename(2): replaces a symlink or file at dest, never descends into a symlinked dir
}

# --- 0. directories we write under ---------------------------------------------------------
umask 022
[[ -L "$KEEP_ROOT" ]] && { /bin/rm -f -- "$KEEP_ROOT"; log "REMOVED ~/.claude-box-migrated (was a symlink)"; }
/usr/bin/install -d -m 0700 "$KEEP_ROOT"
real_dir "$CC"
real_dir "$CC/plugins"
real_dir "$HOME/.tmp"

# --- 1. REMOVE set (D15): deleted, never copied ---------------------------------------------
for p in "$HOME/.git-credentials" "$HOME/.claude-box.env" \
         "$CC/plugins/cache" "$CC/plugins/marketplaces" "$CC/plugins/synced"; do
  if [[ -e "$p" || -L "$p" ]]; then
    /bin/rm -rf --one-file-system -- "$p"     # a symlink as the ARGUMENT is unlinked, not followed
    log "REMOVED ${p/#$HOME/\~}"
  fi
done

# --- 2. MIGRATE set: directory entries moved under the stamp ---------------------------------
for p in .zshenv .zprofile .zshrc .zlogin .profile .bashrc .bash_profile .bash_login \
         .gitconfig .config/git .tmux.conf .config/tmux .npmrc; do
  migrate_entry "$HOME/$p"
done

# --- 3. ~/.claude/settings.json = declared ⊕ (carried − overlay keys) -------------------------
CUR="$CC/settings.json"
existing='{}'
if [[ -f "$CUR" && ! -L "$CUR" ]]; then
  existing="$(/usr/bin/jq -c 'if type == "object" then . else {} end' "$CUR" 2>/dev/null || printf '{}')"
fi
overlay="$(/usr/bin/jq -c 'if type == "object" then . else {} end' "$OVERLAY_PUB" 2>/dev/null || printf '{}')"
/usr/bin/jq -e 'type == "object"' "$NEW_SETTINGS" >/dev/null || { log "BOOT FAILED: $NEW_SETTINGS is not a JSON object"; exit 1; }

new="$(/usr/bin/jq -c -n --argjson keys "$PREF_KEYS" --argjson e "$existing" --argjson o "$overlay" \
        --slurpfile d "$NEW_SETTINGS" '
  def inkeys($k): . as $x | any($k[]; . == $x);
  ($o | keys) as $ovk
  | ($e | with_entries(select((.key | inkeys($keys)) and ((.key | inkeys($ovk)) | not)))) as $carried
  | $d[0] * $carried')"

# policy diff: top-level keys, preference keys stripped from both sides
diff_keys="$(/usr/bin/jq -r -n --argjson keys "$PREF_KEYS" --argjson e "$existing" --argjson n "$new" '
  def inkeys($k): . as $x | any($k[]; . == $x);
  def strip($k): with_entries(select((.key | inkeys($k)) | not));
  ($e | strip($keys)) as $a | ($n | strip($keys)) as $b
  | [ (($a + $b) | keys[]) | select($a[.] != $b[.]) ] | join(" ")')"

# INFO: in-session preference changes the overlay pins (dropped, not migrated)
pinned="$(/usr/bin/jq -r -n --argjson keys "$PREF_KEYS" --argjson e "$existing" --argjson o "$overlay" '
  def inkeys($k): . as $x | any($k[]; . == $x);
  [ $e | to_entries[] | .key as $k | select(($k | inkeys($keys)) and ($o | has($k)) and (.value != $o[$k])) | $k ] | join(" ")')"
[[ -n "$pinned" ]] && log "INFO overlay pins $pinned — in-session values discarded (edit secrets/owner/settings.json to change them)"

if [[ -n "$diff_keys" ]]; then
  migrate_entry "$CUR"              # moves the entry (regular file, symlink or directory) — never cp (cp would follow a symlink)
  log "MIGRATED ~/.claude/settings.json keys: $diff_keys — copy kept at $KEEP/.claude/settings.json; preferences carry forward, policy lives in the image / secrets/owner/settings.json"
elif [[ -L "$CUR" || ( -e "$CUR" && ! -f "$CUR" ) ]]; then
  migrate_entry "$CUR"              # same content, wrong entry type (symlink/dir): still replaced by a regular file
fi
printf '%s\n' "$new" | /usr/bin/jq . | atomic_write "$CUR" 0644

# --- 4. plugin records from the seed (no merge) -----------------------------------------------
P="$CC/plugins"
/usr/bin/jq --arg seed "$SEED" '.plugins |= with_entries(.value |= map(select(.installPath | startswith($seed + "/"))))' \
  "$SEED/installed_plugins.json" | atomic_write "$P/installed_plugins.json" 0644
/usr/bin/jq 'with_entries(.value += {"autoUpdate": false})' "$SEED/known_marketplaces.json" \
  | atomic_write "$P/known_marketplaces.json" 0644
MANAGED_ID="$(/usr/bin/jq -r '.enabledPlugins | to_entries[] | select(.value == true) | .key' /etc/claude-code/managed-settings.json | /usr/bin/head -n1)"
/usr/bin/jq -e --arg id "$MANAGED_ID" --arg seed "$SEED" '.plugins[$id][0].installPath | startswith($seed + "/")' \
  "$P/installed_plugins.json" >/dev/null || { log "BOOT FAILED: seed record for $MANAGED_ID missing or not under $SEED"; exit 1; }

# --- 5. prune stamps: keep the newest $KEEP_STAMPS (names sort chronologically) ---------------
/usr/bin/find "$KEEP_ROOT" -mindepth 1 -maxdepth 1 -type d -name '[0-9]*T[0-9]*Z' -printf '%f\n' \
  | /usr/bin/sort | /usr/bin/head -n -"$KEEP_STAMPS" \
  | while IFS= read -r old; do
      /bin/rm -rf --one-file-system -- "${KEEP_ROOT:?}/$old"
      log "pruned ~/.claude-box-migrated/$old"
    done
