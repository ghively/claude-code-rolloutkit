#!/usr/bin/env bash
# Repository consistency checks. Run by CI and by scripts/test-all.sh.
#
#   1. Every JSON file parses (jq).
#   2. Every YAML file parses (python3 + PyYAML).
#   3. The plugin's copy of the guardrail hook matches hooks/ exactly.
#   4. Each marketplace entry points at a plugin whose plugin.json name matches.
#   5. Each SKILL.md opens with YAML frontmatter that has a description.
#   6. No AWS access key IDs, private key headers, or GitHub tokens are
#      committed (uses the guardrail's own patterns).
set -u
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"
failures=0
ok()  { printf '  ok    %s\n' "$1"; }
bad() { printf '  FAIL  %s\n' "$1"; failures=$((failures + 1)); }

echo "Repository checks"

json_bad=""
while IFS= read -r -d '' f; do
  jq empty "$f" 2>/dev/null || json_bad="$json_bad $f"
done < <(find . -name '*.json' -not -path './.git/*' -print0)
[ -z "$json_bad" ] && ok "all JSON files parse" || bad "JSON does not parse:$json_bad"

if python3 - <<'PY'
import glob, sys, yaml
bad = []
for path in glob.glob("**/*.y*ml", recursive=True) + glob.glob(".github/**/*.y*ml", recursive=True):
    try:
        yaml.safe_load(open(path))
    except Exception as error:
        bad.append(f"{path}: {error}")
if bad:
    print("\n".join(bad))
sys.exit(1 if bad else 0)
PY
then ok "all YAML files parse"; else bad "YAML does not parse"; fi

plugin_scripts="marketplace/plugins/northwind-guardrails/scripts"
if cmp -s hooks/northwind-guard.sh "$plugin_scripts/northwind-guard.sh" &&
   cmp -s hooks/northwind_guard.py "$plugin_scripts/northwind_guard.py"; then
  ok "plugin hook copy matches hooks/"
else
  bad "plugin hook copy differs from hooks/ (run scripts/sync-plugin-hook.sh)"
fi

market="marketplace/.claude-plugin/marketplace.json"
while IFS=$'\t' read -r name source; do
  manifest="marketplace/${source#./}/.claude-plugin/plugin.json"
  if [ -f "$manifest" ] && [ "$(jq -r .name "$manifest")" = "$name" ]; then
    ok "marketplace entry '$name' matches its plugin.json"
  else
    bad "marketplace entry '$name' has no matching $manifest"
  fi
done < <(jq -r '.plugins[] | [.name, .source] | @tsv' "$market")

while IFS= read -r -d '' skill; do
  if [ "$(head -n 1 "$skill")" = "---" ] && sed -n '2,/^---$/p' "$skill" | grep -q '^description: '; then
    ok "frontmatter ok: ${skill#./}"
  else
    bad "missing frontmatter or description: ${skill#./}"
  fi
done < <(find marketplace -name SKILL.md -print0)

if python3 - <<'PY'
import os, re, sys
sys.path.insert(0, "hooks")
import northwind_guard as guard
high_signal = [p for label, p in guard.SECRET_PATTERNS]
hits = []
for root, dirs, files in os.walk("."):
    dirs[:] = [d for d in dirs if d != ".git"]
    for name in files:
        path = os.path.join(root, name)
        try:
            text = open(path, encoding="utf-8").read()
        except (UnicodeDecodeError, OSError):
            continue
        for pattern in high_signal:
            for match in pattern.finditer(text):
                hits.append(f"{path}: {match.group(0)[:12]}...")
if hits:
    print("\n".join(hits))
sys.exit(1 if hits else 0)
PY
then ok "no secret-shaped strings committed"; else bad "secret-shaped strings found"; fi

echo
if [ "$failures" -eq 0 ]; then echo "repository checks: all passed"; else echo "repository checks: ${failures} failed"; exit 1; fi
