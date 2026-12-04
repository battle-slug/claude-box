#!/bin/bash
# Agent-stage plugin rewrite (R5d/R8/R10, boot step 5). Env: HOME, SEED (default /opt/claude-seed).
# Uses GNU coreutils (Debian image): rm --one-file-system, mv -T, install.
set -euo pipefail
SEED=${SEED:-/opt/claude-seed}; JQ=${JQ:-/usr/bin/jq}
P="$HOME/.claude/plugins"
report() { printf 'ATTENTION plugins: %s\n' "$*"; }

# 0. ~/.claude/plugins itself must be a real directory (a planted symlink would redirect the rewrite)
if [ -L "$P" ] || { [ -e "$P" ] && [ ! -d "$P" ]; }; then report "~/.claude/plugins was not a directory (removed)"; rm -f -- "$P"; fi
/usr/bin/install -d -m 0755 "$P"

# 1. R10: what was there before the rewrite
seed_ids=$("$JQ" -c '.plugins | keys' "$SEED/installed_plugins.json")
seed_mps=$("$JQ" -c 'keys' "$SEED/known_marketplaces.json")
if [ -e "$P/installed_plugins.json" ]; then
  foreign=$("$JQ" -r --argjson s "$seed_ids" '[.plugins // {} | keys[] | select(. as $k | $s | index($k) | not)] | join(" ")' "$P/installed_plugins.json" 2>/dev/null || echo "(unparseable installed_plugins.json)")
  [ -z "$foreign" ] || report "plugin records outside the seed: $foreign"
  moved=$("$JQ" -r --argjson s "$seed_ids" '[.plugins // {} | to_entries[] | select(.key as $k | $s | index($k)) | .value[]?.installPath // empty | select(startswith("'"$SEED"'/") | not)] | join(" ")' "$P/installed_plugins.json" 2>/dev/null || true)
  [ -z "$moved" ] || report "seed plugin record pointed outside the seed: $moved"
fi
if [ -e "$P/known_marketplaces.json" ]; then
  fmp=$("$JQ" -r --argjson s "$seed_mps" '[keys[] | select(. as $k | $s | index($k) | not)] | join(" ")' "$P/known_marketplaces.json" 2>/dev/null || echo "(unparseable known_marketplaces.json)")
  [ -z "$fmp" ] || report "marketplaces outside the seed: $fmp"
fi
for d in cache marketplaces synced; do
  [ -e "$P/$d" ] || [ -L "$P/$d" ] || continue
  n=$(find "$P/$d" -mindepth 1 -maxdepth 2 2>/dev/null | wc -l | tr -d ' ')
  report "REMOVED ~/.claude/plugins/$d ($n entries)"
  rm -rf --one-file-system -- "$P/$d"
done

# 2. rewrite the two records from the seed: validated JSON, regular file, 0644, atomic
for f in installed_plugins.json known_marketplaces.json; do
  tmp=$(mktemp "$P/.$f.XXXXXX")
  "$JQ" . "$SEED/$f" > "$tmp"
  chmod 0644 "$tmp"
  rm -rf --one-file-system -- "$P/$f"      # a planted directory/symlink entry is removed, never followed
  mv -T -- "$tmp" "$P/$f"
done
echo "plugins: rewritten from $SEED ($seed_ids)"
