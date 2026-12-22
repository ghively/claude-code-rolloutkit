# Sources

Every Claude Code setting, hook field, plugin field, metric name and IAM action
in this kit was checked against these pages. They were read on **2026-11-16**,
fetched as Markdown (`<page>.md`) from `https://code.claude.com/docs/en/`. The
MCP access page and the sandbox reference were read on 2026-12-22. The hooks,
permissions and managed settings pages were read again that day.

| Page | URL | Used for |
| --- | --- | --- |
| Settings files and precedence | https://code.claude.com/docs/en/settings | Scopes, precedence, `/status` |
| All settings | https://code.claude.com/docs/en/settings-reference | Every key in `managed-settings/documented-keys.txt` |
| Example settings files | https://code.claude.com/docs/en/settings-example | Shape of managed files |
| Environment variables | https://code.claude.com/docs/en/env-vars | `CLAUDE_CODE_DISABLE_FILE_MENTIONS`, Bedrock and OTel variables |
| Deploy managed settings | https://code.claude.com/docs/en/managed-settings | OS locations, `managed-settings.d/`, source order, fail-closed parsing |
| Configure server-managed settings | https://code.claude.com/docs/en/server-managed-settings | Plans, fetch, Bedrock bypass, security limits |
| Set up Claude Code for your organization | https://code.claude.com/docs/en/admin-setup | Overall admin flow, data handling |
| Authentication | https://code.claude.com/docs/en/iam | `forceLoginMethod`, `forceLoginOrgUUID`, `allowedProviders` |
| Configure permissions | https://code.claude.com/docs/en/permissions | Rule syntax, path anchors, what Read rules cover |
| Configure the sandboxed Bash tool | https://code.claude.com/docs/en/sandboxing | `sandbox.*` keys, what runs outside the sandbox |
| Hooks reference | https://code.claude.com/docs/en/hooks | Events, JSON output, exit codes, exec form, `onFailure` |
| Connect Claude Code to tools via MCP | https://code.claude.com/docs/en/mcp | MCP scopes and server setup |
| Control MCP server access | https://code.claude.com/docs/en/managed-mcp | MCP allowlist by URL, command or name |
| Bash sandboxing reference | https://code.claude.com/docs/en/sandbox-reference | What the sandbox does with hosts that are not on the list |
| Create a marketplace | https://code.claude.com/docs/en/plugin-marketplaces | Marketplace layout and hosting |
| Marketplace reference | https://code.claude.com/docs/en/plugins/marketplace-reference | `marketplace.json` fields, `ref` pinning |
| Plugin manifest reference | https://code.claude.com/docs/en/plugins/manifest-reference | `plugin.json` fields (also served at `/plugins-reference`) |
| Add components to a plugin | https://code.claude.com/docs/en/plugins/components | `skills/`, `hooks/hooks.json`, `${CLAUDE_PLUGIN_ROOT}` |
| Manage plugins for your organization | https://code.claude.com/docs/en/plugins/org | `strictKnownMarketplaces`, `enabledPlugins`, `disableSideloadFlags` |
| Extend Claude with skills | https://code.claude.com/docs/en/skills | `SKILL.md` frontmatter, `$ARGUMENTS` |
| Monitoring | https://code.claude.com/docs/en/monitoring-usage | OTel variables, metric names, events, managed destination lock |
| Claude Code on Amazon Bedrock | https://code.claude.com/docs/en/amazon-bedrock | Env vars, IAM actions, model IDs, Guardrails headers |

## Left out on purpose

No setting was left out for lack of documentation. These documented keys were
left out by choice, to keep the tiers readable:

- `sandbox.credentials` (credential masking): powerful, but needs per-tool setup.
- `forceRemoteSettingsRefresh` and `managedSourcesBehavior`: Northwind delivers
  policy by MDM and file first.
- `blockedMarketplaces`: redundant with a strict allowlist.
- `OTEL_LOG_*` content flags: off by default, and should stay off in PCI scope.

## Not verified

The policies, hook and plugins were run on a real Claude Code client (see
`docs/live-client-test.md`). There was no Docker daemon, AWS account or Terraform.

- Prometheus metric and label names (`claude_code_cost_usage`, `user_email`,
  `rollout_phase`) depend on the collector version and
  `add_metric_suffixes: false`. Not checked against a live collector.
- `docker compose config` passes. The stack was never started.
- Terraform was not run (`terraform validate` still to do).
- Bedrock model IDs are the docs' examples. The narrowed IAM resource ARNs and
  whether `bedrock:ListInferenceProfiles` accepts a narrower resource than `*`
  are untested.
- Version-gated features (`onFailure` 2.1.295, `CLAUDE_CODE_DISABLE_FILE_MENTIONS`
  2.1.299, SHA `ref` 2.1.324) are as documented, not tested on those versions.
