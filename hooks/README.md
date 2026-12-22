# Guardrail hook

One hook script with three modes. It looks for card numbers and secrets.

| Mode | Hook event | What it does |
| --- | --- | --- |
| `pre-tool-use` | `PreToolUse`, all tools | Denies the tool call if its input holds a card number or secret. Checks strings, whole numbers and field names. Covers Bash commands, file writes and edits, web fetches and MCP tool calls. |
| `user-prompt-submit` | `UserPromptSubmit` | Blocks a prompt that holds a card number or secret, and keeps the text out of the block message. |
| `post-tool-use` | `PostToolUse`, `Bash` only | Masks card numbers (keeps the last four digits) and secrets in command output before Claude reads it. |

## Files

- `northwind-guard.sh`: the entry point Claude Code runs. Finds `python3`,
  runs the helper, and fails closed if anything breaks.
- `northwind_guard.py`: the detection logic. Standard library only.
- `settings-snippet.json`: how to wire it in a settings file without the plugin.

The `northwind-guardrails` plugin in `marketplace/` carries an identical copy.
After you edit a file here, run `bash scripts/sync-plugin-hook.sh`. CI fails if
the copies differ.

## What it detects

- **Card numbers.** 13 to 19 digits, with optional single spaces or dashes
  between digits, that start like a major card brand (2-series Mastercard, 3,
  4, 5, 6) and pass the Luhn check. The brand check keeps millisecond
  timestamps and most IDs from tripping it. A card number after a date or an
  order number is found when it is printed in a usual layout, such as 4-4-4-4.
  In those layouts, dots, underscores, non-breaking spaces, Unicode hyphens and
  en dashes also count as separators.
- **AWS access key IDs** (`AKIA` or `ASIA` plus 16 characters).
- **PEM private keys** (`-----BEGIN ... PRIVATE KEY-----`). Masking removes the
  whole key, through the END line.
- **GitHub tokens** (`ghp_`, `gho_`, `ghu_`, `ghs_`, `ghr_`, `github_pat_`).
- **Literal password assignments** such as `DB_PASSWORD=...` or
  `"password": "..."`. It skips environment lookups, templates, function calls,
  type names, references such as `args.password`, and obvious placeholders.

Findings never include the full value. Card numbers are reported by their
last four digits, which PCI DSS allows to be displayed.

## How it talks to Claude Code

It follows the [hooks reference](https://code.claude.com/docs/en/hooks):

- A deny is printed as JSON on stdout with exit code 0:
  `hookSpecificOutput.permissionDecision: "deny"` and a
  `permissionDecisionReason`, which Claude sees.
- A blocked prompt uses top-level `decision: "block"` and `reason`, plus
  `hookSpecificOutput.suppressOriginalPrompt: true`.
- Masked Bash output uses `hookSpecificOutput.updatedToolOutput` with the same
  fields the tool returned (`stdout`, `stderr`, `interrupted`, `isImage`). The
  output of a failed command arrives as one string and goes back in `stderr`.
- Nothing on stdout and exit 0 means "no decision".
- If the helper is missing, crashes or runs longer than 8 seconds, a tool call
  or prompt is blocked: the wrapper exits 2, which the docs define as a blocking
  error. The wiring also sets `"onFailure": "block"` for these two events
  (Claude Code 2.1.295 or later), so a missing wrapper blocks too.
- For `post-tool-use` the command has already run, so the wrapper replaces its
  output with a notice that it was withheld.

## Wire it up

Through the plugin (recommended, see `marketplace/`): managed settings
force-enable `northwind-guardrails@northwind-tools`. Its `hooks/hooks.json`
uses `${CLAUDE_PLUGIN_ROOT}` in exec form, so paths with spaces are safe.

The three tiers also wire `post-tool-use` in managed settings. Claude Code runs a
`PostToolUse` hook on a failed command only from there, not from a plugin. So
install both files to `/opt/northwind/claude-guard/` with your MDM and make the
`.sh` executable.

Without the plugin: install the same two files and merge
`settings-snippet.json` into managed settings.

Requirements on each machine: `bash` and `python3` (3.8 or later). On Windows,
run Claude Code in WSL2. Exec form needs a real executable, and the sandbox in
the standard tier needs WSL2 anyway.

## Test it

```bash
bash tests/test_hooks.sh          # runs both copies the way Claude Code does
python3 -m pytest -q tests/       # unit tests for the detection logic
```

Try it by hand:

```bash
echo '{"tool_name":"Bash","tool_input":{"command":"echo 4111-1111-1111-1111"}}' \
  | bash hooks/northwind-guard.sh pre-tool-use
```

## Limits

This is a guardrail for honest mistakes, not data loss prevention.

- It sees tool inputs, prompts and Bash output. It does not see what the
  `Read` tool returns, so a file full of card numbers that Claude reads is not
  masked. Keep cardholder data out of developer workstations and repos.
- The docs say `PreToolUse` does not fire for files referenced with `@` in a
  prompt, unless `CLAUDE_CODE_DISABLE_FILE_MENTIONS=1` is set (the locked-down
  tier sets it).
- `updatedToolOutput` changes only what Claude sees. The command already ran,
  and the docs say telemetry captures the original output.
- Output masking depends on the script in `/opt/northwind/claude-guard/`. If it is
  missing, the plugin still masks commands that succeed, but the output of failed
  commands is not masked. The docs say managed `PostToolUse` hooks run after
  failed calls in the main conversation, so do not count on it in subagents.
- A blocked prompt can still be written to local transcript and history files,
  per the docs.
- Encoded data (base64, hex, URL-encoded, split across lines) and secret formats
  not listed above get through. So do passwords given as `--password value` or
  inside a URL, passwords with a space, comma, quote or bracket in them, and the
  rest of a private key when its BEGIN line is not in the text.
- Card digits separated by tabs or by two or more spaces are not joined, because
  that is how columns of ordinary numbers look. Full-width digits and zero-width
  characters between digits are missed too.
- A 13 to 19 digit ID that starts like a card number has about a one in ten
  chance of passing the Luhn check, and is then blocked. By the same chance, so
  can a long decimal, or a row of small numbers with single spaces between them.
- Public test card numbers are blocked too. Payment teams should load test
  fixtures from files at runtime, or use tokens instead of PANs.
