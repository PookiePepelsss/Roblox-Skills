#!/usr/bin/env bash
# Runs every skills/*/tests/*.spec.luau with the Luau CLI. Each spec runs in a temp folder
# holding the test harness, its own skill's assets, and the spec. Assets find each other with
# require(script.Parent.X) in Roblox; the copies are rewritten to require("./X") for the CLI.
set -euo pipefail
cd "$(dirname "$0")/.."
harness="Roblox Testing/roblox-luau-testing/assets"
status=0
found=0
while IFS= read -r -d '' spec; do
  found=$((found + 1))
  skill_dir="$(dirname "$(dirname "$spec")")"
  work="$(mktemp -d)"
  cp "$harness/TestKit.luau" "$harness/MockDataStore.luau" "$work/"
  cp "$skill_dir"/assets/*.luau "$work/"
  sed -i -E 's/require\(script\.Parent\.(\w+)\)/require(".\/\1")/' "$work"/*.luau
  # The CLI has no warn(); adding it on the first code line keeps line numbers close.
  sed -i '1a local warn = warn or print' "$work"/*.luau
  cp "$spec" "$work/"
  echo "== $spec"
  if ! (cd "$work" && luau "$(basename "$spec")"); then
    status=1
  fi
  rm -r "${work:?}"
done < <(find . -path ./.git -prune -o -path "*/tests/*.spec.luau" -print0)
echo "$found spec files run"
exit $status
