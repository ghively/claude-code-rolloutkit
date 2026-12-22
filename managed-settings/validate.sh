#!/usr/bin/env bash
# Validate the managed settings tiers with jq.
#
# Usage: bash managed-settings/validate.sh [file.json ...]
# With no arguments it checks pilot.json, standard.json and locked-down.json.
#
# Checks, for every file:
#   1. It is valid JSON (Claude Code refuses to start on an unparseable
#      managed settings file, so this matters).
#   2. Every key is on documented-keys.txt (catches typos such as
#      "disableBypassPermissionMode", which Claude Code would ignore).
#   3. It says which tier it is, in the rollout.phase telemetry tag.
#   4. The controls every tier needs have their exact values: login lock,
#      deny rules, bypass mode off, guardrail plugin and output hook on, and
#      only registered marketplaces allowed.
#
# The standard and locked-down tiers must also have the sandbox, managed hooks
# and MCP servers only, one API provider, and so on. Locked-down adds its own.
# A wrong type (true instead of "disable") fails too: Claude Code ignores it.

set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
keys_file="$here/documented-keys.txt"

if [ "$#" -eq 0 ]; then
  set -- "$here/pilot.json" "$here/standard.json" "$here/locked-down.json"
fi

failures=0
check() {  # check FILE DESCRIPTION JQ_FILTER  (filter must output true)
  if [ "$(jq -r "$3" "$1" 2>/dev/null)" = "true" ]; then
    printf '  ok    %s\n' "$2"
  else
    printf '  FAIL  %s\n' "$2"
    failures=$((failures + 1))
  fi
}

has_deny() {  # has_deny FILE RULE: permissions.deny must hold exactly this rule
  if jq -e --arg rule "$2" '.permissions.deny | index([$rule]) != null' "$1" >/dev/null 2>&1; then
    printf '  ok    denies %s\n' "$2"
  else
    printf '  FAIL  no deny rule %s\n' "$2"
    failures=$((failures + 1))
  fi
}

# "**/x" covers the folder Claude Code was started in. "//**/x" covers the whole
# disk, so other projects too. Both are needed: on Linux the sandbox cannot use
# the second form, so the first is what stops other programs inside the project.
required_deny=(
  "Read(~/.aws/**)" "Read(~/.ssh/**)" "Bash(git * --output*)"
)
for path in ".env" ".env.*" "secrets/**" "*.pem" "*.key"; do
  required_deny+=("Read(**/$path)" "Read(//**/$path)")
done
for path in ".env" ".env.*" "secrets/**"; do
  required_deny+=("Edit(**/$path)" "Edit(//**/$path)")
done

for file in "$@"; do
  echo "Checking ${file#"$here"/}"

  if ! jq empty "$file" 2>/dev/null; then
    printf '  FAIL  not valid JSON\n'
    failures=$((failures + 1))
    continue
  fi
  printf '  ok    valid JSON\n'

  # Key names: top level, plus the nested objects whose keys are settings
  # (not free-form maps such as env or enabledPlugins).
  unknown="$(jq -r '
      (keys[]),
      (.permissions // {} | keys[] | "permissions." + .),
      (.sandbox // {} | keys[] | "sandbox." + .),
      (.sandbox.filesystem // {} | keys[] | "sandbox.filesystem." + .),
      (.sandbox.network // {} | keys[] | "sandbox.network." + .)
    ' "$file" | grep -vxF -f <(grep -v '^#' "$keys_file") || true)"
  if [ -z "$unknown" ]; then
    printf '  ok    every key is documented\n'
  else
    printf '  FAIL  undocumented keys: %s\n' "$(echo $unknown)"
    failures=$((failures + 1))
  fi

  # Which tier is this? The tag also has to match the name of a shipped file.
  tier="$(jq -r '.env.OTEL_RESOURCE_ATTRIBUTES // "" | capture("(^|,)rollout[.]phase=(?<phase>[^,]*)").phase' "$file" 2>/dev/null)"
  case "$tier" in
    pilot|standard|locked-down) printf '  ok    tier is %s\n' "$tier" ;;
    *)
      printf '  FAIL  rollout.phase must be pilot, standard or locked-down\n'
      failures=$((failures + 1))
      ;;
  esac
  case "$(basename "$file" .json)" in
    pilot|standard|locked-down)
      if [ "$(basename "$file" .json)" != "$tier" ]; then
        printf '  FAIL  rollout.phase does not match the file name\n'
        failures=$((failures + 1))
      fi
      ;;
  esac

  # Every tier
  check "$file" "login is locked to one organization" \
    '.forceLoginMethod == "claudeai" and (.forceLoginOrgUUID | type == "string" and test("^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$"))'
  for rule in "${required_deny[@]}"; do
    has_deny "$file" "$rule"
  done
  check "$file" "bypass permissions mode is disabled" \
    '.permissions.disableBypassPermissionsMode == "disable"'
  check "$file" "no allow rule covers a whole tool" \
    '[.permissions.allow // [] | .[] | test("^mcp__[^*]+$") or test("^[A-Za-z]+\\([^*)][^)]*\\)$")] | all'
  check "$file" "guardrail plugin is forced on" \
    '.enabledPlugins["northwind-guardrails@northwind-tools"] == true'
  check "$file" "guardrail hook masks Bash output" \
    '[.hooks.PostToolUse[]? | select(.matcher == "Bash") | .hooks[] | select(.type == "command" and (.command | endswith("/northwind-guard.sh")) and .args == ["post-tool-use"])] | length > 0'
  check "$file" "strictKnownMarketplaces is a non-empty allowlist" \
    '(.strictKnownMarketplaces | type == "array") and (.strictKnownMarketplaces | length > 0)'
  check "$file" "enabled plugins come from registered marketplaces" \
    '. as $s | [.enabledPlugins // {} | keys[] | split("@")[1] | in($s.extraKnownMarketplaces // {})] | all'
  check "$file" "registered marketplaces pass the allowlist" \
    '. as $s | [.extraKnownMarketplaces // {} | .[].source as $src | $s.strictKnownMarketplaces | index([$src]) != null] | all'
  check "$file" "the allowlist has only registered marketplaces" \
    '[.extraKnownMarketplaces // {} | .[].source] as $known | [.strictKnownMarketplaces[] as $src | $known | index([$src]) != null] | all'

  if [ "$tier" = standard ] || [ "$tier" = locked-down ]; then
    check "$file" "auto mode is disabled" '.disableAutoMode == "disable"'
    check "$file" "sideload flags are disabled" '.disableSideloadFlags == true'
    check "$file" "only managed hooks run" '.allowManagedHooksOnly == true'
    check "$file" "a minimum version is set" \
      '.requiredMinimumVersion | type == "string" and test("^[0-9]+[.][0-9]+[.][0-9]+$")'
    check "$file" "one API provider is allowed, and Bedrock is on if it is Bedrock" \
      'if .env.CLAUDE_CODE_USE_BEDROCK == "1" then .allowedProviders == ["bedrock"] else .allowedProviders == ["anthropic"] end'
    check "$file" "sandbox is required, with no unsandboxed retry" \
      '.sandbox.enabled == true and .sandbox.failIfUnavailable == true and .sandbox.allowUnsandboxedCommands == false'
    check "$file" "sandbox network allowlist names its hosts" \
      '.sandbox.network.allowedDomains | type == "array" and (map(type == "string" and test("^[*]?[.]?[A-Za-z0-9-]+[.][A-Za-z0-9.-]+$")) | all)'
    check "$file" "MCP servers are limited to the managed allowlist" \
      '.allowManagedMcpServersOnly == true and (.allowedMcpServers | type == "array")'
    check "$file" "MCP allowlist matches URLs or commands, not names" \
      '[.allowedMcpServers[]? | (keys == ["serverUrl"] and (.serverUrl | test("^https://[^*/]+/"))) or (keys == ["serverCommand"] and (.serverCommand | length > 0))] | all'
  fi

  if [ "$tier" = locked-down ]; then
    check "$file" "only managed permission rules count" '.allowManagedPermissionRulesOnly == true'
    check "$file" "only plugins can add skills, agents, hooks and MCP servers" '.strictPluginOnlyCustomization == true'
    check "$file" "only managed domains count" '.sandbox.network.allowManagedDomainsOnly == true'
    check "$file" "file mentions are off" '.env.CLAUDE_CODE_DISABLE_FILE_MENTIONS == "1"'
    has_deny "$file" "WebFetch"
    has_deny "$file" "WebSearch"
  fi
done

echo
if [ "$failures" -eq 0 ]; then
  echo "managed settings: all checks passed"
else
  echo "managed settings: ${failures} check(s) failed"
  exit 1
fi
