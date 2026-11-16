#!/usr/bin/env bash
# Negative tests for managed-settings/validate.sh: broken files must fail.
# Usage: bash tests/test_validate.sh
set -u
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
validator="$repo/managed-settings/validate.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
pass=0; fail=0

expect() {  # expect pass|fail NAME FILE
  if bash "$validator" "$3" >/dev/null 2>&1; then got=pass; else got=fail; fi
  if [ "$got" = "$1" ]; then pass=$((pass + 1)); echo "  ok    $2"; else fail=$((fail + 1)); echo "  FAIL  $2 (got $got)"; fi
}

base="$repo/managed-settings/standard.json"
cp "$base" "$work/good.json"
expect pass "unchanged standard tier passes" "$work/good.json"

printf '{ "permissions": { ' > "$work/broken.json"
expect fail "invalid JSON fails" "$work/broken.json"

jq '. + {"disableBypassPermissionMode": "disable"}' "$base" > "$work/typo.json"
expect fail "misspelled key fails" "$work/typo.json"

jq '.permissions.deny |= map(select(test("\\.env") | not))' "$base" > "$work/no-env.json"
expect fail "missing .env deny rule fails" "$work/no-env.json"

jq 'del(.permissions.disableBypassPermissionsMode)' "$base" > "$work/bypass.json"
expect fail "bypass mode left enabled fails" "$work/bypass.json"

jq '.strictKnownMarketplaces = [{"source": "github", "repo": "someone-else/plugins"}]' "$base" > "$work/allowlist.json"
expect fail "marketplace outside the allowlist fails" "$work/allowlist.json"

echo
echo "validator tests: ${pass} passed, ${fail} failed"
[ "$fail" -eq 0 ]
