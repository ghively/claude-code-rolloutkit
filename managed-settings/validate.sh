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
#   3. permissions.deny has Read rules for .env files and secrets paths.
#   4. Bypass permissions mode is disabled.
#   5. Every plugin in enabledPlugins comes from a marketplace that is
#      registered in extraKnownMarketplaces and allowed by strictKnownMarketplaces.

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

  check "$file" "deny rules block reading .env files" \
    '[.permissions.deny[]? | select(test("^Read\\(.*\\.env"))] | length > 0'
  check "$file" "deny rules block reading secrets paths" \
    '[.permissions.deny[]? | select(test("^Read\\(.*secrets"))] | length > 0'
  check "$file" "bypass permissions mode is disabled" \
    '.permissions.disableBypassPermissionsMode == "disable"'
  check "$file" "strictKnownMarketplaces is a non-empty allowlist" \
    '(.strictKnownMarketplaces | type == "array") and (.strictKnownMarketplaces | length > 0)'
  check "$file" "enabled plugins come from registered marketplaces" \
    '. as $s | [.enabledPlugins // {} | keys[] | split("@")[1] | in($s.extraKnownMarketplaces // {})] | all'
  check "$file" "registered marketplaces pass the allowlist" \
    '. as $s | [.extraKnownMarketplaces // {} | .[].source as $src | $s.strictKnownMarketplaces | index([$src]) != null] | all'
done

echo
if [ "$failures" -eq 0 ]; then
  echo "managed settings: all checks passed"
else
  echo "managed settings: ${failures} check(s) failed"
  exit 1
fi
