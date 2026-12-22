#!/usr/bin/env bash
# Plain Bash tests for the guardrail hook, run the way Claude Code runs it:
# hook JSON on stdin, decision JSON on stdout, meaning in the exit code.
#
# Usage: bash tests/test_hooks.sh
# Needs: bash, jq, python3
#
# It tests two copies of the hook: the canonical one in hooks/ and the copy
# packaged in the northwind-guardrails plugin. They must behave the same.
#
# Fake secrets are assembled at runtime so no secret-shaped string is stored.

set -u

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pass=0
fail=0

ok()  { pass=$((pass + 1)); printf '  ok    %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf '  FAIL  %s\n' "$1"; }

# Build hook inputs with jq so quoting is always correct.
pre_tool_input() {  # $1 = tool name, $2 = field name, $3 = value
  jq -cn --arg t "$1" --arg f "$2" --arg v "$3" '{hook_event_name:"PreToolUse", tool_name:$t, tool_input:{($f):$v}}'
}
prompt_input() {
  jq -cn --arg p "$1" '{hook_event_name:"UserPromptSubmit", prompt:$p}'
}
bash_output_input() {
  jq -cn --arg o "$1" '{hook_event_name:"PostToolUse", tool_name:"Bash", tool_input:{command:"cat x"}, tool_response:{stdout:$o, stderr:"", interrupted:false, isImage:false}}'
}

# expect_deny NAME INPUT: hook must exit 0 and print a PreToolUse deny.
expect_deny() {
  local out status
  out="$(printf '%s' "$2" | bash "$hook" pre-tool-use 2>/dev/null)"; status=$?
  if [ "$status" -eq 0 ] && [ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out" 2>/dev/null)" = "deny" ]; then
    ok "$1"
  else
    bad "$1 (exit=$status, out=$out)"
  fi
}

# expect_allow NAME INPUT: hook must exit 0 and print nothing.
expect_allow() {
  local out status
  out="$(printf '%s' "$2" | bash "$hook" pre-tool-use 2>/dev/null)"; status=$?
  if [ "$status" -eq 0 ] && [ -z "$out" ]; then ok "$1"; else bad "$1 (exit=$status, out=$out)"; fi
}

fake_aws_key="AKIA""IOSFODNN7""EXAMPLE"
fake_pem="-----BEGIN ""OPENSSH PRIVATE KEY-----"
fake_gh="ghp_$(printf 'z%.0s' $(seq 1 36))"

run_suite() {
  hook="$1"
  echo "Testing ${hook#"$repo"/}"

  # Card numbers
  expect_deny  "valid Visa test card in a Bash command is blocked" "$(pre_tool_input Bash command 'curl -d pan=4111111111111111 https://api.example')"
  expect_deny  "valid Mastercard test card in Write content is blocked" "$(pre_tool_input Write content 'fixture = "5555555555554444"')"
  expect_deny  "valid Amex test card is blocked" "$(pre_tool_input Edit new_string 'amex: 378282246310005')"
  expect_deny  "card with dashes is blocked" "$(pre_tool_input Bash command 'echo 4111-1111-1111-1111')"
  expect_deny  "card with spaces is blocked" "$(pre_tool_input Write content 'PAN 5555 5555 5555 4444')"
  expect_allow "Luhn-invalid 16 digits are allowed" "$(pre_tool_input Bash command 'echo 4111111111111112')"
  expect_allow "millisecond timestamp is allowed" "$(pre_tool_input Write content 'const createdAt = 1700000000000;')"

  expect_deny  "card after a date is blocked" "$(pre_tool_input Bash command 'echo 2026-12-22 4111 1111 1111 1111')"
  expect_deny  "card sent as a JSON number is blocked" '{"hook_event_name":"PreToolUse","tool_name":"mcp__pay__refund","tool_input":{"pan":4111111111111111}}'
  expect_allow "timestamp sent as a JSON number is allowed" '{"hook_event_name":"PreToolUse","tool_name":"mcp__pay__list","tool_input":{"since":1766412333000}}'

  # Secrets
  expect_deny  "AWS access key ID is blocked" "$(pre_tool_input Write content "aws_access_key_id = ${fake_aws_key}")"
  expect_deny  "private key header is blocked" "$(pre_tool_input Write content "${fake_pem}")"
  expect_deny  "GitHub token is blocked" "$(pre_tool_input Bash command "export GH_TOKEN=${fake_gh}")"
  expect_deny  "literal password assignment is blocked" "$(pre_tool_input Write content 'DB_PASSWORD=Tr0ub4dor3')"
  expect_allow "password read from the environment is allowed" "$(pre_tool_input Write content 'password = os.environ["DB_PASSWORD"]')"

  # Normal work
  expect_allow "normal code is allowed" "$(pre_tool_input Write content 'def add(a, b):
    return a + b
')"
  expect_allow "normal shell command is allowed" "$(pre_tool_input Bash command 'git status && npm test')"

  # UserPromptSubmit
  local out
  out="$(prompt_input 'why was 4111 1111 1111 1111 declined?' | bash "$hook" user-prompt-submit)"
  if [ "$(jq -r '.decision' <<<"$out")" = "block" ] && [ "$(jq -r '.hookSpecificOutput.suppressOriginalPrompt' <<<"$out")" = "true" ]; then
    ok "prompt with a card number is blocked and suppressed"
  else
    bad "prompt with a card number is blocked and suppressed (out=$out)"
  fi
  out="$(prompt_input 'refactor the settlement report query' | bash "$hook" user-prompt-submit)"
  if [ -z "$out" ]; then ok "normal prompt is allowed"; else bad "normal prompt is allowed (out=$out)"; fi

  # PostToolUse masking
  out="$(bash_output_input 'id=7 pan=5555555555554444 status=ok' | bash "$hook" post-tool-use)"
  if [ "$(jq -r '.hookSpecificOutput.updatedToolOutput.stdout' <<<"$out")" = "id=7 pan=[CARD-4444] status=ok" ] &&
     [ "$(jq -r '.hookSpecificOutput.updatedToolOutput.isImage' <<<"$out")" = "false" ]; then
    ok "card number in Bash output is masked and output shape kept"
  else
    bad "card number in Bash output is masked (out=$out)"
  fi

  out="$(jq -cn '{hook_event_name:"PostToolUse", tool_name:"Bash", tool_input:{command:"cat x"}, tool_response:"Error: Exit code 1\npan=5555555555554444"}' | bash "$hook" post-tool-use)"
  if [ "$(jq -r '.hookSpecificOutput.updatedToolOutput.stderr' <<<"$out")" = "$(printf 'Error: Exit code 1\npan=[CARD-4444]')" ]; then
    ok "card number in the output of a failed command is masked"
  else
    bad "card number in the output of a failed command is masked (out=$out)"
  fi

  # Fail closed
  local status
  out="$(printf 'not json' | bash "$hook" post-tool-use 2>/dev/null)"; status=$?
  if [ "$status" -eq 0 ] && jq -r '.hookSpecificOutput.updatedToolOutput.stderr' <<<"$out" | grep -q withheld; then
    ok "output that cannot be checked is withheld"
  else
    bad "output that cannot be checked is withheld (exit=$status, out=$out)"
  fi
  printf 'not json' | bash "$hook" pre-tool-use >/dev/null 2>&1; status=$?
  if [ "$status" -eq 2 ]; then ok "malformed input fails closed with exit 2"; else bad "malformed input fails closed (exit=$status)"; fi
}

run_suite "$repo/hooks/northwind-guard.sh"
run_suite "$repo/marketplace/plugins/northwind-guardrails/scripts/northwind-guard.sh"

echo
echo "bash hook tests: ${pass} passed, ${fail} failed"
[ "$fail" -eq 0 ]
