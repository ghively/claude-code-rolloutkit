#!/bin/bash
# Live-client test: runs the real Claude Code CLI against the kit's policies, on a
# throwaway Linux box, with no Anthropic account. See docs/live-client-test.md.
#
# Needs: root (for a private mount namespace), unshare, setpriv, jq, python3,
# and Claude Code installed (`claude` on PATH). Nothing is written to the real
# /etc/claude-code: each run bind-mounts a temp folder over it in its own namespace.
# The client talks to tests/live-client/mock_api.py, a scripted stand-in for the
# Messages API, so permissions, hooks and telemetry run for real while the "model"
# only asks for the tool calls each check needs.
set -u
KIT=$(cd "$(dirname "$0")/../.." && pwd)
HERE="$KIT/tests/live-client"
WORK=$(mktemp -d /tmp/kit-live.XXXXXX); chmod 755 "$WORK"
API_PORT=${API_PORT:-8787}; OTLP_PORT=${OTLP_PORT:-4318}
NOBODY=${NOBODY_UID:-65534}
pass=0; fail=0
ok()  { echo "  ok    $1"; pass=$((pass+1)); }
bad() { echo "  FAIL  $1"; fail=$((fail+1)); }

[ "$(id -u)" = 0 ] || { echo "run as root (needs a private mount namespace)"; exit 2; }
command -v claude >/dev/null || { echo "claude not found on PATH"; exit 2; }
CLAUDE=$(command -v claude)
echo "Claude Code $($CLAUDE --version 2>/dev/null)"

made_mountpoint=0
[ -d /etc/claude-code ] || { mkdir /etc/claude-code; made_mountpoint=1; }
cleanup() {
  kill $API_PID $SINK_PID 2>/dev/null
  [ $made_mountpoint = 1 ] && rmdir /etc/claude-code 2>/dev/null
}
trap cleanup EXIT

DEMO=$WORK/demo-app; HOMEDIR=$WORK/home; ETC=$WORK/etc
mkdir -p "$DEMO" "$HOMEDIR" "$ETC"
( cd "$DEMO" && git init -q
  printf 'DB_HOST=db.northwind.example\nDB_PASSWORD=not-a-real-one\n' > .env
  printf 'order 42 paid with 5555 5555 5555 4444 on Monday\n' > cards.txt )
chown -R $NOBODY:$NOBODY "$DEMO" "$HOMEDIR"

python3 -I "$HERE/mock_api.py" $API_PORT "$WORK/requests.jsonl" "$DEMO" >"$WORK/mock.log" 2>&1 & API_PID=$!
python3 -I "$HERE/otlp_sink.py" $OTLP_PORT "$WORK/otlp.jsonl" >"$WORK/sink.log" 2>&1 & SINK_PID=$!
sleep 1

# client <policy> <as: root|user> <claude args...>
client() {
  local pol=$1 as=$2; shift 2
  cp "$pol" "$ETC/managed-settings.json"
  rm -f "$WORK"/requests.jsonl "$WORK"/requests.jsonl.full
  local drop=""; [ "$as" = user ] && drop="setpriv --reuid=$NOBODY --regid=$NOBODY --clear-groups"
  unshare -m bash -c '
    mount --make-rprivate / && mount --bind "$1" /etc/claude-code || exit 99
    cd "$2"; shift 2
    exec env -i HOME="'"$HOMEDIR"'" PATH="'"$(dirname "$CLAUDE")"':/usr/local/bin:/usr/bin:/bin" TERM=dumb \
      ANTHROPIC_BASE_URL=http://127.0.0.1:'"$API_PORT"' ANTHROPIC_API_KEY=sk-ant-test-not-a-real-key \
      DISABLE_AUTOUPDATER=1 timeout 120 '"$drop"' claude "$@"' _ "$ETC" "$DEMO" "$@" </dev/null >"$WORK/out.txt" 2>&1
}
results() { grep -o '"tool_result","content":"[^"]*' "$WORK/requests.jsonl.full" 2>/dev/null | sed 's/.*"content":"//'; }
nreq()    { [ -f "$WORK/requests.jsonl" ] && wc -l < "$WORK/requests.jsonl" || echo 0; }

# The real tiers, unchanged
client "$KIT/managed-settings/pilot.json" user -p "HELLO"
grep -q forceLoginOrgUUID "$WORK/out.txt" && [ "$(nreq)" = 0 ] \
  && ok "pilot.json: an API-key login is refused because login is locked to the org" \
  || bad "pilot.json: API-key login was not refused"
client "$KIT/managed-settings/pilot.json" user plugin marketplace add "$KIT/marketplace"
grep -q "blocked by enterprise policy" "$WORK/out.txt" \
  && ok "pilot.json: an unapproved marketplace (a local folder) is blocked" \
  || bad "pilot.json: unapproved marketplace was not blocked"
for t in standard locked-down; do
  client "$KIT/managed-settings/$t.json" user -p "HELLO"
  [ "$(nreq)" = 0 ] && grep -qi "ANTHROPIC_BASE_URL\|forceLogin\|sandbox" "$WORK/out.txt" \
    && ok "$t.json: refuses to start here, before any API call" \
    || bad "$t.json: started when it should not have"
done
for p in "$KIT/marketplace" "$KIT/marketplace/plugins/northwind-guardrails" "$KIT/marketplace/plugins/northwind-runbooks"; do
  client "$KIT/managed-settings/pilot.json" user plugin validate "$p"
  grep -q "Validation passed" "$WORK/out.txt" && ok "claude plugin validate: ${p#$KIT/}" || bad "claude plugin validate: ${p#$KIT/}"
done

# The workshop's demo copy of pilot.json (docs/workshop/demo-steps.md step 3),
# with telemetry sent over OTLP/HTTP to the local sink instead of the collector
jq 'del(.forceLoginMethod, .forceLoginOrgUUID, .strictKnownMarketplaces, .extraKnownMarketplaces, .enabledPlugins)
    | .env.OTEL_EXPORTER_OTLP_PROTOCOL = "http/protobuf"
    | .env.OTEL_EXPORTER_OTLP_ENDPOINT = "http://127.0.0.1:'"$OTLP_PORT"'"
    | .env.OTEL_METRIC_EXPORT_INTERVAL = "1000" | .env.OTEL_LOGS_EXPORT_INTERVAL = "1000"' \
  "$KIT/managed-settings/pilot.json" > "$WORK/demo.json"
echo '{}' > "$WORK/none.json"
DEMOPOL=$WORK/demo.json

client "$DEMOPOL" user plugin marketplace add "$KIT/marketplace"
client "$DEMOPOL" user plugin install northwind-guardrails@northwind-tools
client "$DEMOPOL" user plugin install northwind-runbooks@northwind-tools
client "$DEMOPOL" user plugin list
grep -q northwind-guardrails "$WORK/out.txt" && grep -q northwind-runbooks "$WORK/out.txt" \
  && ok "both plugins install from the kit's marketplace" || bad "plugins did not install"

client "$WORK/none.json" user --dangerously-skip-permissions -p "WRITEFAKE"
if [ -f "$DEMO/fixture.txt" ]; then
  rm -f "$DEMO/fixture.txt"
  client "$DEMOPOL" user --dangerously-skip-permissions -p "WRITEFAKE"
  [ ! -f "$DEMO/fixture.txt" ] && ok "bypass mode: works with no policy, ignored under pilot" || bad "bypass mode still writes under pilot"
else
  bad "bypass control: with no policy the write should have gone through"
fi
rm -f "$DEMO/fixture.txt"

client "$DEMOPOL" user -p "READENV";  results | grep -q "denied" && ok "Read of .env is denied" || bad "Read of .env was not denied"
client "$DEMOPOL" user -p "CATENV";   results | grep -q "denied" && ok "cat .env through Bash is denied" || bad "cat .env through Bash was not denied"
client "$DEMOPOL" user --allowedTools "Bash(curl *)" -p "CURLIT"
results | grep -q "haven't granted" && ok "curl needs approval, even with --allowedTools 'Bash(curl *)'" || bad "curl ran without approval"

client "$DEMOPOL" user -p "Customer says card 4111 1111 1111 1111 was charged twice, look into it."
grep -q "ending 1111" "$WORK/out.txt" && [ "$(nreq)" = 0 ] \
  && ok "a prompt with a card number is blocked before it reaches the API" || bad "card-number prompt was not blocked"
client "$DEMOPOL" user --permission-mode acceptEdits -p "WRITEKEY"
results | grep -q "aws_access_key_id" && [ ! -f "$DEMO/config.py" ] \
  && ok "a file write with an AWS key ID is blocked" || bad "AWS key write was not blocked"
client "$DEMOPOL" user --permission-mode acceptEdits -p "WRITEFAKE"
[ -f "$DEMO/fixture.txt" ] && ok "a number that fails the Luhn check is allowed" || bad "Luhn-failing number was blocked"
client "$DEMOPOL" user --allowedTools "Bash(echo *)" -p "ECHOPAN"
results | grep -q "ending 1111" && ok "a Bash command with a card number is blocked" || bad "Bash command with a card number ran"
client "$DEMOPOL" user --allowedTools "Bash(cat *)" -p "CATCARDS"
results | grep -q "\[CARD-4444\]" && ! grep -q "5555 5555 5555 4444" "$WORK/requests.jsonl.full" \
  && ok "a card number in command output is masked before the model sees it" || bad "card number in output was not masked"
client "$DEMOPOL" user -p "/northwind-runbooks:change-request"
grep -q "Draft a change request" "$WORK/requests.jsonl.full" && ok "the runbook command loads from the plugin" || bad "runbook command did not load"

sleep 3
if grep -q '/v1/metrics' "$WORK/otlp.jsonl" 2>/dev/null && grep -q '/v1/logs' "$WORK/otlp.jsonl" \
   && grep -aq 'rollout.phase' "$WORK/otlp.jsonl.bodies" && grep -aq 'claude_code.cost.usage' "$WORK/otlp.jsonl.bodies"; then
  ok "telemetry from the managed env reaches the receiver, tagged rollout.phase=pilot"
else
  bad "no telemetry reached the receiver"
fi

echo
echo "live-client tests: $pass passed, $fail failed  (work files in $WORK)"
[ $fail = 0 ]
