#!/usr/bin/env bash
# Copy the canonical guardrail hook from hooks/ into the northwind-guardrails
# plugin. A plugin can only use files inside its own directory, so the plugin
# carries its own copy. CI runs scripts/check-repo.sh, which fails if the
# copies drift apart.
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dest="$repo/marketplace/plugins/northwind-guardrails/scripts"
mkdir -p "$dest"
cp "$repo/hooks/northwind-guard.sh" "$repo/hooks/northwind_guard.py" "$dest/"
chmod +x "$dest/northwind-guard.sh" "$dest/northwind_guard.py" 2>/dev/null || true
echo "Synced hook into ${dest#"$repo"/}"
