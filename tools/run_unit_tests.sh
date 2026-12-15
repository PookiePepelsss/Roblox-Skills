#!/usr/bin/env bash
# Runs every skills/*/tests/*.spec.luau with the Luau CLI. Each spec runs in a temp folder
# holding TestKit, its own skill's assets, and the spec, so string requires ("./Ledger") resolve.
set -euo pipefail
cd "$(dirname "$0")/.."
testkit="Roblox Testing/roblox-luau-testing/assets/TestKit.luau"
status=0
found=0
while IFS= read -r -d '' spec; do
  found=$((found + 1))
  skill_dir="$(dirname "$(dirname "$spec")")"
  work="$(mktemp -d)"
  cp "$testkit" "$work/"
  cp "$skill_dir"/assets/*.luau "$work/"
  cp "$spec" "$work/"
  echo "== $spec"
  if ! (cd "$work" && luau "$(basename "$spec")"); then
    status=1
  fi
  rm -r "${work:?}"
done < <(find . -path ./.git -prune -o -path "*/tests/*.spec.luau" -print0)
echo "$found spec files run"
exit $status
