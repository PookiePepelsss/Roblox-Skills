#!/usr/bin/env bash
# Rebuilds every .skill package listed in tools/skills.txt from its source folder.
set -euo pipefail
cd "$(dirname "$0")/.."
while IFS= read -r pair; do
  [ -z "$pair" ] && continue
  folder="${pair%%:*}"; skill="${pair##*:}"
  rm -f "${folder:?}/${skill:?}.skill"
  (cd "$folder" && zip -qrX "$skill.skill" "$skill" -x "*__pycache__*")
  echo "built $folder/$skill.skill"
done < tools/skills.txt
