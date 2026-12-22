# Security team FAQ

Ten questions Northwind's security team asked, with short answers. Each one
links to the Claude Code docs page it relies on (read 2026-11-16; answers 3, 5 and
6 re-read 2026-12-22).

**1. Can a developer override our policy?**
Not from their own settings. User files, project files and `--settings` never
override a managed value. A local administrator can edit the managed file
itself, so MDM should redeploy it.
[Deploy managed settings: What a developer can change](https://code.claude.com/docs/en/managed-settings#what-a-developer-can-change)

**2. Can Claude read `.env` files, SSH keys or cloud credentials?**
Not with its file tools, given our `Read` deny rules. They cover the whole disk,
so other projects on the machine too. Those rules also cover Bash file commands
Claude Code recognizes, such as `cat`, but not every program. From the standard
tier on, the sandbox `denyRead` list keeps all Bash subprocesses out of `~/.aws`,
`~/.ssh` and `~/.config/gh` at the OS level. It does not list `.env` files, so a
script that opens another project's `.env` itself is not stopped on Linux.
[Configure permissions: Read and Edit](https://code.claude.com/docs/en/permissions#read-and-edit),
[Sandboxing](https://code.claude.com/docs/en/sandboxing#what-the-sandbox-restricts)

**3. Does the hook stop card data from reaching the model?**
It blocks card numbers in prompts and tool inputs and masks them in Bash
output, also when the command fails. If it can't check some output, it withholds
it. It does not see Read tool results or `@` file mentions by default. It is a
guardrail, not DLP.
[Hooks reference](https://code.claude.com/docs/en/hooks), `hooks/README.md`

**4. Can a developer turn the hook off?**
Not in the standard tier. The plugin is force-enabled in managed
`enabledPlugins`, and `allowManagedHooksOnly` blocks other hooks. Hooks from
force-enabled plugins still run.
[Settings reference](https://code.claude.com/docs/en/settings-reference),
[Plugins for your organization](https://code.claude.com/docs/en/plugins/org)

**5. Can someone install an unreviewed plugin or MCP server?**
Not from the standard tier on. `strictKnownMarketplaces` allows only our
marketplace (in the pilot too), and `disableSideloadFlags` stops `--plugin-dir`.
`allowManagedMcpServersOnly` with `allowedMcpServers` limits MCP servers to one
URL in standard and to none in locked-down. The list matches the server's URL,
not its name, because a developer picks the name. Servers that run as a local
command are all refused. To approve one, add its exact command as a
`serverCommand` entry. That does not check its environment variables or what the
command runs, so prefer a URL. The pilot tier does not limit MCP servers.
[Plugins for your organization: Restrict what users can install](https://code.claude.com/docs/en/plugins/org#restrict-what-users-can-install),
[Control MCP server access](https://code.claude.com/docs/en/managed-mcp)

**6. Can Claude send data to an arbitrary host?**
In the locked-down tier, Bash commands can only reach the sandbox allowlist. In
the standard tier, Claude Code asks the developer before a command reaches any
other host. WebFetch and MCP servers run outside the sandbox and follow
permission rules, so the locked-down tier denies WebFetch and WebSearch outright.
The pilot tier has no sandbox. It only asks before `curl` and `wget`.
[Sandboxing: What runs outside the sandbox](https://code.claude.com/docs/en/sandboxing#what-runs-outside-the-sandbox),
[Hosts by permission mode](https://code.claude.com/docs/en/sandbox-reference#hosts-outside-your-allowed-domains)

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
Yes, with Amazon Bedrock. The Bedrock version of a tier allows no other provider.
Those users do not receive server-managed settings,
so their policy must come from MDM or the file. On Team, Enterprise, API and
cloud provider plans, Anthropic does not train models on your code or prompts.
[Claude Code on Amazon Bedrock](https://code.claude.com/docs/en/amazon-bedrock),
[Admin setup: Review data handling](https://code.claude.com/docs/en/admin-setup#review-data-handling)
