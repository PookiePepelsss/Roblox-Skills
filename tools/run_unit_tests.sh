#!/usr/bin/env bash
# Runs every skill's tests/*.spec.luau against that skill's assets on the fake Roblox server that
# ships with the testing skill, so this also proves the runner users get.
set -uo pipefail
cd "$(dirname "$0")/.."
runner="Roblox Testing/roblox-luau-testing/scripts/run_specs.py"
status=0
while IFS= read -r -d '' tests; do
  python3 "$runner" "$tests" --src "$(dirname "$tests")/assets" || status=1
done < <(find . -path ./.git -prune -o -type d -name tests -path "*/roblox-luau-*/tests" -print0 | sort -z)
exit $status
