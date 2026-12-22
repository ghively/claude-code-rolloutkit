#!/usr/bin/env bash
# Run every check and test in the kit. CI runs the same checks, one step each.
# Needs: bash, jq, python3 with pytest and PyYAML.
set -u
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo"
status=0
run() { echo; echo "==> $*"; "$@" || status=1; }

run bash managed-settings/validate.sh
run bash tests/test_validate.sh
run bash tests/test_hooks.sh
run python3 -m pytest -q -p no:cacheprovider tests/
run bash scripts/check-repo.sh

echo
if [ "$status" -eq 0 ]; then echo "ALL CHECKS PASSED"; else echo "SOME CHECKS FAILED"; fi
exit "$status"
