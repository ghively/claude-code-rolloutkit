# Claude Code rollout kit: scope, limits and what has not been tested

Moved out of the README so it can stay short. Nothing here is hidden: this is the full list.

## Limits

- **Hooks are a guardrail, not DLP.** The hook catches honest mistakes. It
  does not see what the Read tool returns, it misses encoded data, and the docs
  say `PreToolUse` does not fire for `@` file mentions unless
  `CLAUDE_CODE_DISABLE_FILE_MENTIONS=1`. The real control is keeping
  cardholder data out of developer environments.
- **Managed settings have a precedence order you must plan for.** By default
  Claude Code uses one managed source: server-managed first, then MDM or OS
  policy, then the file. A server-managed policy can hide your MDM file. Bedrock
  users never get server-managed settings, so they need MDM or the file.
- **Policy is client-side.** A local administrator can edit the managed file.
  A modified client ignores everything. MDM should redeploy on a schedule.
- **Deny rules are not a sandbox.** `Read` denies cover Claude's file tools and
  the Bash file commands Claude Code recognizes, not every subprocess. The
  sandbox covers Bash only. MCP servers and hooks run outside it.
- **The sandbox does not run on native Windows.** With `failIfUnavailable`,
  Windows developers must use WSL2.
- **Telemetry carries identity.** Metrics include user email. Content logging
  is off by default and should stay off in PCI scope.
- **Tested on a real Claude Code client, not against live services.** On
  2026-12-09, `tests/live-client/run.sh` ran Claude Code 2.1.341 against these
  policy files in a throwaway Linux sandbox: 19 of 19 checks passed (see
  `docs/live-client-test.md`). The "model" was a scripted stand-in, so this
  tests the policy, hooks and telemetry, not how Claude behaves. No signed-in
  Claude account, collector, Grafana, AWS account or Terraform run was used,
  and the sandbox tiers' network allowlist was not exercised. See
  `docs/sources.md` for what else is unverified.
- **Not compliance advice.** Ask your QSA how this fits your PCI DSS scope.

