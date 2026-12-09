# Live-client test

`tests/live-client/run.sh` runs the real Claude Code CLI against the kit's
policy files on a throwaway Linux machine, with no Anthropic account. CI does
not run it, because it needs root and an installed client.

## How it works

- Each client run gets its own mount namespace, with a temp folder mounted over
  `/etc/claude-code`, so the policy is read from the real managed-settings path
  and nothing is written to the machine's own `/etc/claude-code`.
- The client runs as an unprivileged user, with a throwaway `HOME` and no
  credentials.
- `tests/live-client/mock_api.py` stands in for the Messages API. It asks for
  one scripted tool call per check (read `.env`, run `curl`, write an AWS key,
  and so on) and logs every request, so the test can see what reached the
  "model".
- `tests/live-client/otlp_sink.py` stands in for the OpenTelemetry collector
  and logs what the client sends over OTLP/HTTP.

So the client's own permission engine, managed-settings handling, plugin
loading, hooks and telemetry run for real. The model's choices do not: the
stand-in decides which tool calls are made.

## Result on 2026-12-09

Claude Code 2.1.341, Linux container, run as root with the client dropped to
an unprivileged user. 19 of 19 checks passed.

| Check | Policy | Result |
| --- | --- | --- |
| An API-key login is refused because login is locked to the org | `pilot.json` as shipped | pass |
| A marketplace from a local folder is blocked as not approved | `pilot.json` as shipped | pass |
| The client refuses to start without its sandbox, before any API call | `standard.json`, `locked-down.json` as shipped | pass |
| `claude plugin validate` passes the marketplace and both plugins | | pass |
| Both plugins install from the kit's marketplace | demo copy | pass |
| `--dangerously-skip-permissions` writes a file with no policy, and is ignored under the pilot policy | none, then demo copy | pass |
| Reading `.env` is denied, with the Read tool and with `cat` in Bash | demo copy | pass |
| `curl` waits for approval, even when `--allowedTools 'Bash(curl *)'` allows it | demo copy | pass |
| A prompt with a card number is blocked and never reaches the API | demo copy | pass |
| A file write with an AWS access key ID is blocked | demo copy | pass |
| A 16-digit number that fails the Luhn check is allowed | demo copy | pass |
| A Bash command with a card number in it is blocked | demo copy | pass |
| A card number in command output reaches the model as `[CARD-4444]` | demo copy | pass |
| `/northwind-runbooks:change-request` loads from the plugin | demo copy | pass |
| Telemetry set in the policy's `env` reaches the receiver, tagged `rollout.phase=pilot` | demo copy | pass |

"Demo copy" is `pilot.json` with the login lock and marketplace keys removed,
as in step 3 of `docs/workshop/demo-steps.md`. For the test, telemetry goes over
OTLP/HTTP to the local receiver instead of gRPC to the collector.

One finding was fixed along the way: the workshop's masking demo used a
command with the card number in it, which the hook blocks before it runs.
The demo now reads the number from a file.

## What this does not test

- How a real Claude model behaves under these policies.
- Login with a real Claude account or org (`forceLoginOrgUUID` was only seen to
  refuse an API key).
- The sandbox itself: `standard.json` and `locked-down.json` were only seen to
  refuse to start without `bubblewrap` and `socat`. The network allowlist and
  `denyRead` were not run.
- The monitoring stack (collector, Prometheus, Grafana), gRPC export, Bedrock,
  Terraform and server-managed settings.
- Windows and macOS.

## Run it

On a throwaway Linux VM or container with Claude Code, `jq`, `python3`,
`unshare` and `setpriv`:

```bash
sudo bash tests/live-client/run.sh
```
