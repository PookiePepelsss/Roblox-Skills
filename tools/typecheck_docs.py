#!/usr/bin/env python3
"""Strict type check of the complete Luau examples inside every skill's Markdown.

A fenced block counts as complete when it starts with --!strict. Each one becomes a module next
to a copy of every asset, so examples that use the assets are checked against their real types.
Requires that point at the reader's own game (Weapons, Shop...) cannot resolve; those modules
are untyped, and only that kind of error is ignored.
Usage: python3 tools/typecheck_docs.py PATH_TO_luau-lsp PATH_TO_globalTypes.d.luau
"""
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
WORK = ROOT / ".typecheck"


def module(path: Path) -> dict:
    return {"name": path.stem, "className": "ModuleScript", "filePaths": [str(path.relative_to(ROOT))]}


def main(lsp: str, definitions: str) -> int:
    shutil.rmtree(WORK, ignore_errors=True)
    server, shared, vfx, tools = (WORK / name for name in ("server", "shared", "vfx", "tools"))
    assets = sorted(ROOT.glob("*/roblox-luau-*/assets/*.luau"))
    for target in (server, shared, vfx, tools):
        target.mkdir(parents=True)
        for asset in assets:
            shutil.copy(asset, target / asset.name)
    origins = {}
    for document in sorted(ROOT.glob("*/roblox-luau-*/**/*.md")):
        text = document.read_text()
        for match in re.finditer(r"^```lua\n(--!strict\n.*?)^```", text, re.S | re.M):
            name = f"Doc{len(origins) + 1}"
            path = server / f"{name}.luau"
            path.write_text(match.group(1))
            line = text[: match.start()].count("\n") + 2
            origins[name] = (document.relative_to(ROOT), line)
    # A planted misuse of a real asset: if this goes unreported, the check is not working.
    canary = "Doc0"
    origins[canary] = (Path("canary"), 1)
    (server / f"{canary}.luau").write_text(
        '--!strict\nlocal Cooldowns = require(script.Parent.Cooldowns)\n'
        'local wrong: string = Cooldowns.new({ Dash = { seconds = 1 } }).tryUse("p", "Dash")\nreturn wrong\n'
    )
    shared_nodes = [module(p) for p in sorted(shared.glob("*.luau"))]
    tree = {
        "name": "Game",
        "className": "DataModel",
        "children": [
            {
                "name": "ServerStorage",
                "className": "ServerStorage",
                "children": [{"name": "AnimationTools", "className": "Folder", "children": [module(p) for p in sorted(tools.glob("*.luau"))]}],
            },
            {
                "name": "ReplicatedStorage",
                "className": "ReplicatedStorage",
                "children": [{"name": "Shared", "className": "Folder", "children": shared_nodes + [{"name": "Vfx", "className": "Folder", "children": [module(p) for p in sorted(vfx.glob("*.luau"))]}]}],
            },
            {
                "name": "ServerScriptService",
                "className": "ServerScriptService",
                "children": [{"name": "Server", "className": "Folder", "children": [module(p) for p in sorted(server.glob("*.luau"))]}],
            },
        ],
    }
    (ROOT / "sourcemap.json").write_text(json.dumps(tree))
    files = [str((server / f"{name}.luau").relative_to(ROOT)) for name in origins]
    result = subprocess.run(
        [lsp, "analyze", "--platform=roblox", f"--definitions:@roblox={definitions}", "--sourcemap=sourcemap.json", "--no-strict-dm-types", *files],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    problems, caught = [], False
    for line in (result.stdout + result.stderr).splitlines():
        found = re.search(r"(Doc\d+)\.luau(?: \[[^\]]*\])?[(:](\d+)[,:]\d+\)?.*?:\s*(.*)", line)
        if not found or found.group(1) not in origins:
            continue
        if re.search(
            r"Unknown require|unsupported path|LocalUnused|FunctionUnused|ImportUnused"
            # The reader's own modules and values: Weapons, Shop, Violations, player...
            r"|Key '\w+' not found in external type '(?:Folder|ServerStorage|ServerScriptService)'"
            r"|Unknown type '(?:Types|Inventory|Item)\.|Unknown global",
            line,
        ):
            continue  # snippets define things for the reader to use
        if found.group(1) == canary:
            caught = True
            continue
        document, start = origins[found.group(1)]
        problems.append(f"{document}:{start + int(found.group(2)) - 1}  {found.group(3)}")
    shutil.rmtree(WORK)
    if not caught:
        print("the planted type error was not caught: asset types are not resolving")
        return 1
    print(f"type-checked {len(origins) - 1} documentation examples, {len(problems)} problems")
    print("\n".join(problems))
    return 1 if problems else 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(sys.argv[1], sys.argv[2]))
