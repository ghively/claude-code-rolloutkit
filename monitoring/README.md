# Monitoring

Claude Code exports OpenTelemetry metrics and events. This folder is a local
stack to see them, built from the
[monitoring docs](https://code.claude.com/docs/en/monitoring-usage).

```
Claude Code --OTLP gRPC :4317--> OTel Collector --:8889--> Prometheus --> Grafana :3000
                                       └── events (logs) --> debug output (send to your SIEM in production)
```

## Run it

```bash
cd monitoring
GRAFANA_ADMIN_PASSWORD='choose-one' docker compose up -d
set -a; source claude-code-otel.env; set +a
claude
```

Open http://localhost:3000. The "Claude Code rollout (Northwind)" dashboard is
provisioned in the "Claude Code" folder. The first metric to look for is
`claude_code.session.count`, which Claude Code sends when a session starts.

For the fleet, do not ask developers to export variables. Put them in the
`env` block of managed settings, as all three tiers in `managed-settings/` do.
Managed values win over developer values. The docs add that when managed
settings set `OTEL_EXPORTER_OTLP_ENDPOINT`, Claude Code also removes
developer-set per-signal endpoints, so no single signal can be pointed at
another collector. Set the exporter selectors there too, since a developer
can otherwise turn a signal off (Claude Code 2.1.223 or later for this lock).

## Metrics on the dashboard

Only metric names from the docs are used. The collector turns dots into
underscores and, with `add_metric_suffixes: false`, adds no unit or `_total`
suffix.

| Panel | Metric (docs name) | Prometheus name |
| --- | --- | --- |
| Sessions started, active users | `claude_code.session.count` | `claude_code_session_count` |
| Cost, cost by model, top users | `claude_code.cost.usage` | `claude_code_cost_usage` |
| Tokens by type | `claude_code.token.usage` | `claude_code_token_usage` |
| Lines of code added and removed | `claude_code.lines_of_code.count` | `claude_code_lines_of_code_count` |
| Edit decisions, by decision and by source | `claude_code.code_edit_tool.decision` | `claude_code_code_edit_tool_decision` |

The `source` label on edit decisions shows who decided: `config` (a settings
rule), `hook`, or a user choice. That is a cheap way to see how often policy,
not people, is making the call.

`rollout.phase` comes from `OTEL_RESOURCE_ATTRIBUTES` in each tier and becomes
the `rollout_phase` label, which the dashboard filters on.

## Choices and caveats

- **Temporality.** Claude Code defaults to delta. Prometheus wants cumulative,
  so the env sets `OTEL_EXPORTER_OTLP_METRICS_TEMPORALITY_PREFERENCE=cumulative`.
- **Cost is an estimate.** Use your billing data (Anthropic console or AWS Cost
  Explorer for Bedrock) as the source of truth.
- **Content is off by default.** Prompt text, tool details and raw API bodies
  are only exported if you set `OTEL_LOG_USER_PROMPTS`, `OTEL_LOG_TOOL_DETAILS`,
  `OTEL_LOG_TOOL_CONTENT` or `OTEL_LOG_RAW_API_BODIES`. In a PCI environment,
  leave them off. Turning them on would copy whatever developers typed into
  your telemetry store.
- **Identity is on by default.** Metrics carry `user.email` and account IDs.
  Treat the metrics store as internal data.
- **Events need a log backend.** Tool decisions and hook executions arrive as
  events (`claude_code.tool_decision` and others). This demo prints them with
  the collector's debug exporter. Send them to your SIEM for audit.

## What was checked

`docker-compose.yml` passes `docker compose config`. The YAML and dashboard
JSON parse in CI. The stack was not started in the build environment (no
Docker daemon), so the exact Prometheus names and labels are unverified
against a live collector. If a panel is empty, check the names on
http://localhost:9090 first.
