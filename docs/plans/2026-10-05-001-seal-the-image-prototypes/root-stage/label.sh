SCHEMA=2
_schema_of() { docker inspect --type "$1" -f '{{ index .Config.Labels "claude-box.schema" }}' "$2" 2>/dev/null || true; }
_check_schema() {
  local got; got="$(_schema_of "$1" "$2")"
  [[ "$got" == "$SCHEMA" ]] || die "$1 '$2' predates this launcher (schema label: '${got:-none}', want $SCHEMA) — run 'claude-box build' (image) or 'claude-box down <repo>' (container)"
}
