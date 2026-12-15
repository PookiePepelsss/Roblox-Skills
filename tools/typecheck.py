#!/usr/bin/env python3
"""Strict type check of every skill's assets/*.luau with luau-lsp and Roblox type definitions.

Builds a sourcemap that places each skill's assets in a Folder as ModuleScripts, so
`require(script.Parent.X)` resolves between files of the same skill.
Usage: python3 tools/typecheck.py PATH_TO_luau-lsp PATH_TO_globalTypes.d.luau
"""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def main(lsp: str, definitions: str) -> int:
    folders = []
    files = []
    for pair in (ROOT / "tools" / "skills.txt").read_text().splitlines():
        if not pair.strip():
            continue
        folder, skill = pair.split(":")
        assets = sorted((ROOT / folder / skill / "assets").glob("*.luau"))
        if not assets:
            continue
        children = []
        for path in assets:
            relative = str(path.relative_to(ROOT))
            children.append({"name": path.stem, "className": "ModuleScript", "filePaths": [relative]})
            files.append(relative)
        folders.append({"name": skill, "className": "Folder", "children": children})
    sourcemap = {
        "name": "Game",
        "className": "DataModel",
        "children": [{"name": "ServerStorage", "className": "ServerStorage", "children": folders}],
    }
    (ROOT / "sourcemap.json").write_text(json.dumps(sourcemap))
    command = [
        lsp,
        "analyze",
        "--platform=roblox",
        f"--definitions:@roblox={definitions}",
        "--sourcemap=sourcemap.json",
        "--no-strict-dm-types",
        *files,
    ]
    print(f"type-checking {len(files)} files")
    return subprocess.run(command, cwd=ROOT).returncode


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(sys.argv[1], sys.argv[2]))
