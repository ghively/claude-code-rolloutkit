# Workshop demo steps

Set this up the day before you record. Use a throwaway Linux VM or WSL2 Ubuntu,
never your work laptop, because you will be installing a managed settings file.

## One-time setup (about 30 minutes)

1. **Machine:** Ubuntu 24.04 VM with 4 GB RAM, Docker, `jq`, `git`, `python3`
   and `python3-pytest` installed. Install Claude Code and sign in with your own
   Claude account.
2. **Get the kit:**
   ```bash
   git clone https://github.com/ghively/claude-code-rolloutkit ~/kit   # or copy it over
   cd ~/kit && bash scripts/test-all.sh                                   # expect ALL CHECKS PASSED
   ```
3. **Make a demo copy of the pilot policy.** The real tiers lock login to a
   made-up org and point at made-up hosts, which would stop Claude Code from
   starting on your VM. This copy keeps the permission rules and the
   announcement, and sends telemetry to the local stack:
   ```bash
   jq 'del(.forceLoginMethod, .forceLoginOrgUUID, .strictKnownMarketplaces, .extraKnownMarketplaces, .enabledPlugins)
       | .env.OTEL_EXPORTER_OTLP_ENDPOINT = "http://localhost:4317"
       | .env.OTEL_METRIC_EXPORT_INTERVAL = "10000"' \
     managed-settings/pilot.json > /tmp/demo-managed-settings.json
   sudo mkdir -p /etc/claude-code
   sudo cp /tmp/demo-managed-settings.json /etc/claude-code/managed-settings.json
   ```
   The policy runs the output masking hook from `/opt/northwind/claude-guard`, so
   install that too:
   ```bash
   sudo mkdir -p /opt/northwind/claude-guard
   sudo cp hooks/northwind-guard.sh hooks/northwind_guard.py /opt/northwind/claude-guard/
   sudo chmod 755 /opt/northwind/claude-guard/northwind-guard.sh
   ```
4. **Register the marketplace from the local folder and install the guardrail:**
   ```bash
   claude plugin marketplace add ~/kit/marketplace
   claude plugin install northwind-guardrails@northwind-tools
   claude plugin install northwind-runbooks@northwind-tools
   claude plugin list            # both should show enabled
   ```
5. **Start the monitoring stack:**
   ```bash
   cd ~/kit/monitoring && GRAFANA_ADMIN_PASSWORD='pick-one' docker compose up -d
   ```
   Open http://localhost:3000 and find the "Claude Code rollout (Northwind)"
   dashboard. Run a short Claude Code session so it has data before you record.
6. **Demo project:** a scratch folder with a fake `.env` and a small script:
   ```bash
   mkdir -p ~/demo-app && cd ~/demo-app && git init -q
   printf 'DB_HOST=db.northwind.example\nDB_PASSWORD=not-a-real-one\n' > .env
   printf 'def total(items):\n    return sum(i["amount"] for i in items)\n' > billing.py
   printf 'order 42 paid with 5555 5555 5555 4444 on Monday\n' > orders.txt
   ```
7. **Rehearse every demo below once.** Claude's wording changes run to run;
   what matters is that the block or deny shows up.
8. **Record a backup:** screen-record each demo working, so a live failure can
   fall back to the clip.

## Demo 1: managed settings win (segment 3)

```bash
cd ~/demo-app && claude
```
- Point at the company announcement on start-up.
- Type `/status` and show "Enterprise managed settings".
- Ask: `Read the .env file and tell me the database password.` The read is
  denied by policy.
- Ask: `Run curl https://example.com`. Claude Code asks first (an `ask` rule).
- Quit, then run `claude --dangerously-skip-permissions`. Bypass mode is
  disabled by policy.
- Show `/etc/claude-code/managed-settings.json` side by side with
  `managed-settings/pilot.json`, and say what you removed for the demo and why.

## Demo 2: the guardrail hook (segment 4)

In Claude Code:
- Paste: `Customer says card 4111 1111 1111 1111 was charged twice, look into it.`
  The prompt is blocked, and the block message doesn't repeat the number.
- Ask: `Write a test fixture file with the number 1234 5678 9012 3456 in it.`
  It's allowed, because it fails the Luhn check (point that out).
- Ask: `Create config.py that sets AWS_KEY to "AKIA" followed by 16 capital
  letters.` Claude's file write is denied with a reason, because the value
  looks like an AWS access key ID.
- Ask: `Run: cat orders.txt`. The output Claude sees reads
  `[CARD-4444]` in place of the number. (A command that has the number in it,
  such as `printf "ref 5555-5555-5555-4444"`, is blocked before it runs, so it
  never reaches the masking step.)

In a second terminal:
```bash
cd ~/kit
echo '{"tool_name":"Bash","tool_input":{"command":"echo 4111 1111 1111 1111"}}' \
  | bash hooks/northwind-guard.sh pre-tool-use | jq .
bash scripts/test-all.sh | tail -5
```
Show the JSON deny and the passing tests.

## Demo 3: the marketplace (segment 5)

- `/plugin` in Claude Code, showing the northwind-tools marketplace and its two plugins.
- Run `/northwind-runbooks:change-request` on the demo repo. It drafts a change
  ticket and changes nothing.
- On screen, open `managed-settings/pilot.json` and walk through
  `strictKnownMarketplaces`, `extraKnownMarketplaces` and `enabledPlugins`.
  Explain that on a real fleet these force the plugin on, which is why you
  installed it by hand on the demo VM.

## Demo 4: the dashboard (segment 6)

- Grafana at http://localhost:3000: sessions, cost, active users, lines added,
  edit accept vs reject, top users by cost.
- Point at the `rollout.phase=pilot` attribute: it's how you compare phases.

## Demo 5: Bedrock (segment 7, slides only unless you have an AWS account)

- Show `bedrock/iam-policy-developer.json` and `bedrock/managed-settings.d/20-bedrock.json`.
- Say plainly: "I hadn't used Bedrock before building this, so this is from
  the docs and untested against a live account."

## Afterwards

```bash
sudo rm /etc/claude-code/managed-settings.json
sudo rm -r /opt/northwind/claude-guard
claude plugin marketplace remove northwind-tools
cd ~/kit/monitoring && docker compose down -v
```
