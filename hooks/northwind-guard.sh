#!/usr/bin/env bash
# northwind-guard.sh: Claude Code hook entry point for the Northwind guardrail.
#
# Usage (Claude Code runs this for you; see hooks/settings-snippet.json):
#   northwind-guard.sh pre-tool-use        < hook-input.json
#   northwind-guard.sh user-prompt-submit  < hook-input.json
#   northwind-guard.sh post-tool-use       < hook-input.json
#
# What it does:
#   1. Finds python3.
#   2. Passes the hook's JSON input to northwind_guard.py, which does the
#      detection and prints the hook's JSON decision.
#   3. Fails closed. If the helper is missing or crashes, a pre-tool-use or
#      user-prompt-submit check exits 2, which the hooks docs define as a
#      blocking error. We do not let a broken guardrail wave things through.
#
# Exit codes (per https://code.claude.com/docs/en/hooks#exit-code-output):
#   0  success; any JSON on stdout carries the decision
#   2  blocking error; stderr is shown as the reason
#   1  non-blocking error (post-tool-use only, because the tool already ran)

set -u

mode="${1:-}"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
helper="${script_dir}/northwind_guard.py"

case "$mode" in
  pre-tool-use|user-prompt-submit) fail_code=2 ;;
  post-tool-use)                   fail_code=1 ;;
  *)
    echo "northwind-guard: unknown mode '${mode}'. Use pre-tool-use, user-prompt-submit or post-tool-use." >&2
    exit 2
    ;;
esac

fail() {
  echo "northwind-guard: $1 Blocking to stay safe. Contact #platform-ai." >&2
  exit "$fail_code"
}

python_bin="$(command -v python3 || true)"
[ -n "$python_bin" ] || fail "python3 was not found on PATH."
[ -f "$helper" ]     || fail "helper not found at ${helper}."

# Read all of stdin once, then hand it to the helper.
input="$(cat)"

output="$(printf '%s' "$input" | "$python_bin" "$helper" "$mode")"
status=$?
[ "$status" -eq 0 ] || fail "helper exited with status ${status}."

# Print the decision (if any). Nothing printed means "no decision".
if [ -n "$output" ]; then
  printf '%s\n' "$output"
fi
exit 0
