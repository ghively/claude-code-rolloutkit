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

# change EXPECTED NAME JQ_EDIT [TIER]: apply an edit to a tier and validate it
n=0
change() {
  n=$((n + 1))
  jq "$3" "$repo/managed-settings/${4:-standard}.json" > "$work/case-$n.json"
  expect "$1" "$2" "$work/case-$n.json"
}

guardrail='.enabledPlugins["northwind-guardrails@northwind-tools"]'
for tier in pilot standard locked-down; do
  change pass "$tier: unchanged copy passes" '.' "$tier"
  change fail "$tier: guardrail plugin switched off fails" "$guardrail = false" "$tier"
  change fail "$tier: no forced plugins fails" 'del(.enabledPlugins)' "$tier"
  change fail "$tier: no output masking hook fails" 'del(.hooks)' "$tier"
  change fail "$tier: login organization removed fails" 'del(.forceLoginOrgUUID)' "$tier"
  change fail "$tier: allowing all of Bash fails" '.permissions.allow = ["Bash"]' "$tier"
  change fail "$tier: allowing Bash(*) fails" '.permissions.allow = ["Bash(*)"]' "$tier"
  change fail "$tier: a marketplace host pattern fails" \
    '.strictKnownMarketplaces += [{"source": "hostPattern", "hostPattern": ".*"}]' "$tier"
  change fail "$tier: deny rules for this folder only fail" '.permissions.deny |= map(select(contains("//**/") | not))' "$tier"
done
change fail "an unrelated .env rule does not count" \
  '.permissions.deny |= map(select(test("[.]env") | not)) + ["Read(./docs/.env.example)"]'
for tier in standard locked-down; do
  change fail "$tier: sandbox off fails" '.sandbox.enabled = false' "$tier"
  change fail "$tier: unsandboxed retry fails" '.sandbox.allowUnsandboxedCommands = true' "$tier"
  change fail "$tier: network allowlist of * fails" '.sandbox.network.allowedDomains = ["*"]' "$tier"
  change fail "$tier: disableAutoMode with the wrong type fails" '.disableAutoMode = true' "$tier"
  change fail "$tier: user hooks allowed fails" '.allowManagedHooksOnly = false' "$tier"
  change fail "$tier: MCP allowlist by name fails" '.allowedMcpServers = [{"serverName": "northwind-tickets"}]' "$tier"
  change fail "$tier: two API providers fail" '.allowedProviders = ["anthropic", "bedrock"]' "$tier"
done
change fail "locked-down: user permission rules allowed fails" '.allowManagedPermissionRulesOnly = false' locked-down
change fail "locked-down: WebFetch allowed fails" '.permissions.deny -= ["WebFetch"]' locked-down
change fail "a file with no tier tag fails" 'del(.env.OTEL_RESOURCE_ATTRIBUTES)'

mkdir "$work/shipped"
jq '.env.OTEL_RESOURCE_ATTRIBUTES = "rollout.phase=pilot"' "$base" > "$work/shipped/standard.json"
expect fail "standard.json tagged as pilot fails" "$work/shipped/standard.json"

# The Bedrock policy is a tier merged with the Bedrock file (bedrock/README.md)
for tier in standard locked-down; do
  jq -s '.[0] * .[1]' "$repo/managed-settings/$tier.json" "$repo/bedrock/managed-settings.d/20-bedrock.json" > "$work/bedrock-$tier.json"
  expect pass "$tier merged with the Bedrock file passes" "$work/bedrock-$tier.json"
done

echo
echo "validator tests: ${pass} passed, ${fail} failed"
[ "$fail" -eq 0 ]
