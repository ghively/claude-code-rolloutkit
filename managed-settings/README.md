# Managed settings

Managed settings are the policy layer. Nothing a developer puts in their own
settings files, or passes with `--settings`, overrides a managed key. This
folder has three tiers. Each one is a complete `managed-settings.json`.

| File | Use it for | What it adds |
| --- | --- | --- |
| `pilot.json` | Phase 1, 10 pilot users | Login locked to the Northwind org. Bypass mode off. Deny rules for `.env`, secrets, keys. Ask before `git push`, `curl`, `kubectl`, `terraform apply`. Approved marketplace only. Guardrail plugin forced on. Telemetry on. |
| `standard.json` | Phases 2 and 3, team then org | Everything in pilot, plus: only managed hooks run, sandbox required with no unsandboxed retry, network allowlist, MCP allowlist, sideload flags rejected, auto mode off, minimum version 2.1.295. |
| `locked-down.json` | Repos near the cardholder data environment | Everything in standard, plus: only managed permission rules count, an explicit allow list, no WebFetch or WebSearch, no `curl`/`wget`/`ssh`/`scp`, no user or project skills, agents, hooks or MCP servers, network allowlist locked to managed domains, `@file` mentions go through the Read tool. |

All values are synthetic. `11111111-2222-3333-4444-555555555555` stands in for
your claude.ai organization UUID. `*.northwind.example` hosts do not exist.

## Where Claude Code reads managed settings

From the [managed settings page](https://code.claude.com/docs/en/managed-settings):

| OS | File-based location | OS policy location |
| --- | --- | --- |
| macOS | `/Library/Application Support/ClaudeCode/managed-settings.json` | Configuration profile, `com.anthropic.claudecode` managed preferences domain |
| Linux and WSL | `/etc/claude-code/managed-settings.json` | None |
| Windows | `C:\Program Files\ClaudeCode\managed-settings.json` | `Settings` value (REG_SZ JSON) under `HKLM\SOFTWARE\Policies\ClaudeCode` |

Notes from the docs:

- A `managed-settings.d/` folder next to the file is merged after it, in
  alphabetical order. Lists combine, single values from later files win. Use
  it to let separate teams own separate parts. `bedrock/managed-settings.d/20-bedrock.json`
  is an example drop-in.
- The legacy Windows path `C:\ProgramData\ClaudeCode\managed-settings.json` is not read.
- `HKCU\SOFTWARE\Policies\ClaudeCode` is user-writable. Treat it as a
  convenience default, not enforcement.
- WSL reads only `/etc/claude-code` unless an admin-only Windows source sets
  `wslInheritsWindowsSettings: true`.
- If a managed file is present but is not valid JSON, Claude Code refuses to
  start. That is why `validate.sh` exists.

## Server-managed settings

[Server-managed settings](https://code.claude.com/docs/en/server-managed-settings)
are the same keys, set in the claude.ai admin console and fetched by Claude
Code at startup and then hourly.

- They need a Claude for Teams or Enterprise plan and the Owner or Primary Owner role.
- Per-group policies need Enterprise. On Teams one policy applies to everyone.
- They rank above MDM and file policy. By default Claude Code uses the
  highest-ranked source that has policy keys and skips the rest
  (`managedSourcesBehavior` can change this to `"merge"`).
- They are a client-side control, not a security boundary. On a device you do
  not manage, a user can tamper with the cached copy. The docs say endpoint
  (MDM or file) delivery gives stronger guarantees on managed devices.
- `forceRemoteSettingsRefresh: true` makes startup fail closed if the fetch fails.
- **Amazon Bedrock users do not get them.** If `CLAUDE_CODE_USE_BEDROCK` (or
  another `CLAUDE_CODE_USE_*` variable) is exported, Claude Code skips the fetch.
  For Bedrock users, deliver policy by MDM or file.
- **Login keys need device delivery.** The docs say to deploy `forceLoginMethod`
  and `forceLoginOrgUUID` through device management, because server-managed
  settings only arrive after the user has signed in.

Northwind's choice: MDM (Jamf for macOS, Intune for Windows) plus the file on
Linux build hosts, so every provider gets policy. Server-managed settings are
added later for cloud sessions, which only receive server-managed policy.

## Validate before you deploy

```bash
bash managed-settings/validate.sh
```

It checks that each tier parses, that every key is in
`documented-keys.txt` (a list checked against the settings reference), that
deny rules cover `.env` and secrets paths, that bypass mode is disabled, and
that every forced plugin comes from an allowed, registered marketplace.

## Confirm a policy reached a machine

Run `/status` in Claude Code. The `Setting sources` line should show
`Enterprise managed settings` and the source in parentheses. `claude doctor`
lists entries Claude Code dropped.

## Why some choices were made

- **Deny rules are not the sandbox.** The docs say `Read` deny rules cover
  Claude's file tools and the Bash file commands Claude Code recognizes, such
  as `cat` and `sed`, but not every subprocess. `standard.json` adds the
  sandbox, which enforces file and network limits at the OS level for Bash.
- **The sandbox has its own blind spots.** It wraps Bash commands only. Hooks,
  MCP servers and the built-in file and web tools run outside it, and follow
  permission rules instead.
- **`failIfUnavailable: true` stops Claude Code on native Windows**, where the
  sandbox does not run. Northwind runs Windows developers in WSL2.
- **Hooks stay on under `allowManagedHooksOnly`** because the guardrail plugin
  is force-enabled in managed `enabledPlugins`. The docs exempt hooks from
  force-enabled plugins, matched on the full `plugin@marketplace` ID.
- **`requiredMinimumVersion: 2.1.295`** is the first version the docs list for
  the hook `onFailure` field. The locked-down tier needs 2.1.299 for
  `CLAUDE_CODE_DISABLE_FILE_MENTIONS`.
- **Telemetry variables live here** because the docs say Claude Code ignores
  the OpenTelemetry exporter variables in a repository's `.claude/settings.json`.
