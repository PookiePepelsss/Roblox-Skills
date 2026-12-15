#!/usr/bin/env bash
# Rebuilds every .skill package from its source folder. Run after editing a skill.
set -euo pipefail
cd "$(dirname "$0")/.."
for pair in "Luau Programming:roblox-luau-programming" "Luau Reviewer:roblox-luau-reviewer" "Roblox Testing:roblox-luau-testing"; do
  folder="${pair%%:*}"; skill="${pair##*:}"
  rm -f "$folder/$skill.skill"
  (cd "$folder" && zip -qrX "$skill.skill" "$skill" -x "*__pycache__*")
  echo "built $folder/$skill.skill"
done
