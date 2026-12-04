# Build-time assertion: the managed file carries exactly the expected top-level keys
# (unknown/typo'd keys are silently ignored by Claude Code 2.1.221 — no warning).
def expected: ["permissions","skipDangerousModePermissionPrompt","allowManagedHooksOnly",
  "allowManagedMcpServersOnly","allowedMcpServers","strictKnownMarketplaces",
  "disableSideloadFlags","enabledPlugins","hooks","disableClaudeAiConnectors"];
(keys_unsorted - expected) as $extra | (expected - keys_unsorted) as $missing
| if ($extra|length)==0 and ($missing|length)==0 then "managed-settings.json keys OK"
  else error("managed-settings.json keys: extra=\($extra) missing=\($missing)") end
