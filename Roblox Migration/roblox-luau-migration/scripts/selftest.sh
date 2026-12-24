#!/usr/bin/env bash
# The legacy fixture must report each planted issue; the modern one must report nothing.
set -u
cd "$(dirname "$0")/.."
status=0
out=$(python3 scripts/inventory.py evals/fixtures/legacy.lua)
for item in "wait x1" "spawn x1" "body movers x1" "FindPartOnRay x1" "Instance.new(parent) x1" "SetAsync x1" "GetAsync+SetAsync x1" "polling loop x1" "not strict x1"; do
  echo "$out" | grep -qF "$item" || { echo "MISSING: $item"; status=1; }
done
python3 scripts/inventory.py evals/fixtures/modern.luau | grep -q "1 files scanned, 0 need work" || { echo "modern fixture flagged"; status=1; }
work="$(mktemp -d)"
cp evals/fixtures/codemod_in.lua "$work/file.lua"
python3 scripts/codemod.py "$work/file.lua" >/dev/null
cmp -s evals/fixtures/codemod_in.lua "$work/file.lua" || { echo "codemod dry run changed the file"; status=1; }
python3 scripts/codemod.py --write "$work/file.lua" | grep -q "REVIEW .*tick()" || { echo "codemod did not flag tick()"; status=1; }
diff evals/fixtures/codemod_out.lua "$work/file.lua" || { echo "codemod output differs"; status=1; }
rm -r "${work:?}"
[ $status -eq 0 ] && echo "selftest ok"
exit $status
