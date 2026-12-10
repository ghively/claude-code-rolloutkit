# Claude Code rollout kit

**Northwind Payments wants 200 engineers on Claude Code in 30 days without
cardholder data leaving scope.**

Northwind is a made-up payment processor with systems in PCI DSS scope. This
repository is the kit its platform team uses to get there. Every setting in it
was checked against the Claude Code docs on 2026-11-16. All names, hosts,
account numbers and IDs are synthetic.

## What this kit is

A set of files an admin can read, test and deploy:

- **Managed settings** in three tiers, from a light pilot policy to a
  locked-down policy for repos near the cardholder data environment (CDE).
- **A guardrail hook** that blocks card numbers and secrets in prompts and tool
  calls, and masks them in Bash output.
- **A private plugin marketplace** that ships the hook and two read-only
  runbooks, and the settings that lock Claude Code to it.
- **A monitoring stack** (OpenTelemetry Collector, Prometheus, Grafana) with a
  rollout dashboard.
- **Amazon Bedrock setup** for teams that must keep model traffic in AWS.
- **Docs** for the security team: a one-page checklist, an FAQ and the sources.

It is a starting point, not a product. Read the limits section before you use it.

## The four phases

| Phase | Who | Policy | What to turn on |
| --- | --- | --- | --- |
| 1. Pilot (week 1) | 10 volunteers from two teams | `managed-settings/pilot.json` | Login locked to the Northwind org. Bypass mode off. Deny rules for `.env`, secrets and keys. Ask before `git push`, `curl`, `kubectl`, `terraform apply`. Approved marketplace only. Guardrail plugin forced on. Telemetry to the collector. Stand up `monitoring/`. |
| 2. Team (weeks 2 to 3) | About 40 engineers on the payments platform team | `managed-settings/standard.json` | Sandbox required for Bash, with a network allowlist. Only managed hooks run. MCP allowlist. Sideload flags off. Auto mode off. Minimum Claude Code version. Bedrock drop-in for teams that need it. |
| 3. Org (weeks 3 to 4) | All 200 engineers | `standard.json` for everyone, `locked-down.json` for CDE-adjacent repos and their engineers | Explicit allow list. Only managed permission rules. No web tools. No user or project skills, hooks or MCP servers. `@file` mentions routed through the Read tool. |
| 4. Steady state (day 30 on) | Everyone | Same tiers, reviewed monthly | Raise `requiredMinimumVersion` after each review. Pin the marketplace to a reviewed commit. Send events to the SIEM. Review denied and rejected actions on the dashboard. |

Managed settings apply per machine, not per repo. "Locked-down for CDE repos"
means the MDM group for engineers who work on those repos gets
`locked-down.json`. Keep cardholder data off all developer machines either way.

Exit criteria for each phase are in `docs/rollout-checklist.md`.

## Quick start

You need `bash`, `jq` and `python3` with `pytest` and `PyYAML`.

```bash
git clone https://github.com/ghively/claude-code-rolloutkit && cd claude-code-rolloutkit
bash scripts/test-all.sh                      # every validator and test
bash managed-settings/validate.sh             # just the policy files
echo '{"tool_name":"Bash","tool_input":{"command":"echo 4111 1111 1111 1111"}}' \
  | bash hooks/northwind-guard.sh pre-tool-use   # see a deny
```

To try a tier on a Linux test machine, copy it into place and start Claude Code:

```bash
sudo mkdir -p /etc/claude-code
sudo cp managed-settings/pilot.json /etc/claude-code/managed-settings.json
claude    # then run /status and look for "Enterprise managed settings"
```

The marketplace and telemetry hosts in the tiers (`*.northwind.example`) do not
exist. Replace them with yours first, or Claude Code will fail to fetch the
marketplace.

## Repo map

```
managed-settings/   pilot.json, standard.json, locked-down.json, validate.sh,
                    documented-keys.txt, README (OS locations, server-managed settings)
hooks/              northwind-guard.sh + northwind_guard.py, settings-snippet.json, README
marketplace/        .claude-plugin/marketplace.json
                    plugins/northwind-guardrails   the hook, as a plugin
                    plugins/northwind-runbooks     incident-triage skill, change-request command
monitoring/         docker-compose.yml, otel-collector-config.yaml, prometheus.yml,
                    grafana/ (datasource, dashboard), claude-code-otel.env, README
bedrock/            IAM policies, Terraform, managed-settings.d drop-in, env example, README
docs/               rollout-checklist.md, faq.md, sources.md, live-client-test.md,
                    workshop/ (demo steps, slides)
tests/              pytest for the detector, bash tests for the hook and the validator
                    live-client/ (a real Claude Code client in a sandbox, not run in CI)
scripts/            test-all.sh, check-repo.sh, sync-plugin-hook.sh
.github/workflows/  ci.yml runs scripts/test-all.sh
```

## Risk, control, file

| Risk | Control | File |
| --- | --- | --- |
| Developer signs in with a personal account | `forceLoginMethod` and `forceLoginOrgUUID` | `managed-settings/*.json` |
| Developer loosens the policy locally | Managed settings outrank user, project and `--settings` values | `managed-settings/*.json` |
| Claude skips permission prompts | `disableBypassPermissionsMode` and `disableAutoMode` set to `"disable"` | `standard.json`, `locked-down.json` (bypass off in all tiers) |
| Claude reads `.env`, keys or cloud credentials | `Read` deny rules, plus sandbox `denyRead` for Bash | `managed-settings/*.json` |
| A Bash command sends data to an unknown host | Sandbox network allowlist, no unsandboxed retry | `standard.json`, `locked-down.json` |
| Card number or secret in a prompt or tool call | `UserPromptSubmit` and `PreToolUse` hook, fails closed | `hooks/`, `marketplace/plugins/northwind-guardrails/` |
| Card number or secret in command output | `PostToolUse` hook masks Bash output | same |
| Developer installs an unreviewed plugin | `strictKnownMarketplaces`, `disableSideloadFlags`, `strictPluginOnlyCustomization` | `managed-settings/*.json`, `marketplace/` |
| Developer adds an unreviewed MCP server | `allowManagedMcpServersOnly` and `allowedMcpServers` | `standard.json`, `locked-down.json` |
| Developer removes the guardrail hook | Plugin force-enabled in `enabledPlugins`, `allowManagedHooksOnly` | `managed-settings/*.json` |
| Old client without the needed features | `requiredMinimumVersion` | `standard.json`, `locked-down.json` |
| No visibility into usage or cost | OpenTelemetry metrics, destination locked in managed settings | `monitoring/`, `env` in each tier |
| Model traffic must stay in the company AWS org | Bedrock provider, least-privilege IAM, pinned models | `bedrock/` |
| A broken policy file ships | jq validator in CI, documented-key check | `managed-settings/validate.sh`, `.github/workflows/ci.yml` |

## Honest limits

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

## License

MIT. See `LICENSE`.
