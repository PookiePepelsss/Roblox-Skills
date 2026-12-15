#!/usr/bin/env bash
# Fails when a .skill package does not match its source folder (one edited without the other).
set -euo pipefail
cd "$(dirname "$0")/.."
status=0
while IFS= read -r pair; do
  [ -z "$pair" ] && continue
  folder="${pair%%:*}"; skill="${pair##*:}"
  tmp=$(mktemp -d)
  unzip -q "$folder/$skill.skill" -d "$tmp"
  if ! diff -rq -x __pycache__ "$tmp/$skill" "$folder/$skill" >/dev/null; then
    echo "OUT OF DATE: $folder/$skill.skill (run tools/build.sh)"
    diff -rq -x __pycache__ "$tmp/$skill" "$folder/$skill" || true
    status=1
  fi
  rm -r "${tmp:?}"
done < tools/skills.txt
[ $status -eq 0 ] && echo "packages match sources"
exit $status
