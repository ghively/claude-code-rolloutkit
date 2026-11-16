# Security team FAQ

Ten questions Northwind's security team asked, with short answers. Each one
links to the Claude Code docs page it relies on (read 2026-11-16).

**1. Can a developer override our policy?**
Not from their own settings. User files, project files and `--settings` never
override a managed value. A local administrator can edit the managed file
itself, so MDM should redeploy it.
[Deploy managed settings: What a developer can change](https://code.claude.com/docs/en/managed-settings#what-a-developer-can-change)

**2. Can Claude read `.env` files, SSH keys or cloud credentials?**
Not with its file tools, given our `Read` deny rules. Those rules also cover
Bash file commands Claude Code recognizes, but not every program. The sandbox
`denyRead` list covers all Bash subprocesses at the OS level.
[Configure permissions: Read and Edit](https://code.claude.com/docs/en/permissions#read-and-edit),
[Sandboxing](https://code.claude.com/docs/en/sandboxing#what-the-sandbox-restricts)

**3. Does the hook stop card data from reaching the model?**
It blocks card numbers in prompts and tool inputs and masks them in Bash
output. It does not see Read tool results or `@` file mentions by default. It
is a guardrail, not DLP.
[Hooks reference](https://code.claude.com/docs/en/hooks), `hooks/README.md`

**4. Can a developer turn the hook off?**
Not in the standard tier. The plugin is force-enabled in managed
`enabledPlugins`, and `allowManagedHooksOnly` blocks other hooks. Hooks from
force-enabled plugins still run.
[Settings reference](https://code.claude.com/docs/en/settings-reference),
[Plugins for your organization](https://code.claude.com/docs/en/plugins/org)

**5. Can someone install an unreviewed plugin or MCP server?**
No. `strictKnownMarketplaces` allows only our marketplace, `disableSideloadFlags`
stops `--plugin-dir`, and `allowManagedMcpServersOnly` with `allowedMcpServers`
limits MCP servers.
[Plugins for your organization: Restrict what users can install](https://code.claude.com/docs/en/plugins/org#restrict-what-users-can-install),
[MCP](https://code.claude.com/docs/en/mcp)

**6. Can Claude send data to an arbitrary host?**
Bash commands can only reach the sandbox allowlist. WebFetch and MCP servers
run outside the sandbox and follow permission rules, so the locked-down tier
denies WebFetch and WebSearch outright.
[Sandboxing: What runs outside the sandbox](https://code.claude.com/docs/en/sandboxing#what-runs-outside-the-sandbox)

**7. Can developers skip permission prompts?**
No. Bypass permissions mode is disabled in every tier, and auto mode is
disabled from the standard tier on.
[Configure permissions: Permission modes](https://code.claude.com/docs/en/permissions#permission-modes)

**8. Do prompts or code end up in our telemetry?**
Not by default. Prompt text, tool details and raw API bodies need explicit
`OTEL_LOG_*` flags, which we leave off. Metrics do include user email.
[Monitoring](https://code.claude.com/docs/en/monitoring-usage)

**9. What if the policy fails to load?**
An unparseable managed file stops Claude Code from starting, which is why CI
validates it. For server-managed settings, `forceRemoteSettingsRefresh` makes
startup fail closed. Run `/status` to see the active source.
[Deploy managed settings: Check that a policy is in force](https://code.claude.com/docs/en/managed-settings#check-that-a-policy-is-in-force),
[Server-managed settings: Enforce fail-closed startup](https://code.claude.com/docs/en/server-managed-settings#enforce-fail-closed-startup)

**10. Can model traffic stay inside our AWS organization?**
Yes, with Amazon Bedrock. Those users do not receive server-managed settings,
so their policy must come from MDM or the file. On Team, Enterprise, API and
cloud provider plans, Anthropic does not train models on your code or prompts.
[Claude Code on Amazon Bedrock](https://code.claude.com/docs/en/amazon-bedrock),
[Admin setup: Review data handling](https://code.claude.com/docs/en/admin-setup#review-data-handling)
