#!/usr/bin/env bash
# Every Luau asset and every Luau code block in every skill's references must pass the
# programming linter (deliberate before-examples are marked OLD/BAD and skipped).
# The mocks define GetAsync/SetAsync on purpose, so they are excluded.
set -uo pipefail
cd "$(dirname "$0")/.."
files=()
while IFS= read -r -d '' f; do files+=("$f"); done < <(find . -path ./.git -prune -o \( -path "*/assets/*.luau" -o -path "*/references/*.md" -o -name "SKILL.md" \) -not -name "MockDataStore.luau" -not -name "MockRoblox.luau" -print0)
out=$(python3 "Luau Programming/roblox-luau-programming/scripts/lint_luau.py" "${files[@]}")
if echo "$out" | grep -q "^FAIL"; then
  echo "$out" | grep -v "^ok"
  exit 1
fi
if ! unknown=$(python3 "Luau Programming/roblox-luau-programming/scripts/check_api.py" "${files[@]}"); then
  echo "$unknown"
  exit 1
fi
echo "all skill code passes the linter (${#files[@]} files)"
