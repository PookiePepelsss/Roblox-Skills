#!/usr/bin/env python3
"""Fails when the four copies of the deprecated-API list drift apart.

Each skill must stay self-contained, so the list lives in several places: programming references + linter,
reviewer references + scanner, migration mapping table + inventory script. For every
API below, the two tables must mention it and both tools must flag a sample.
"""
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROG = ROOT / "Luau Programming" / "roblox-luau-programming"
REV = ROOT / "Luau Reviewer" / "roblox-luau-reviewer"
MIG = ROOT / "Roblox Migration" / "roblox-luau-migration"

# (table keyword, sample line that both tools must flag)
APIS = [
    ("wait(", "wait(1)"),
    ("spawn(", "spawn(function() end)"),
    ("delay(", "delay(1, function() end)"),
    ("tick(", "local t = tick()"),
    ("Instance.new(class, parent)", 'local p = Instance.new("Part", workspace)'),
    ("BodyVelocity", 'local b = Instance.new("BodyVelocity")'),
    ("RotVelocity", "local v = part.RotVelocity"),
    ("FindPartOnRay", "local hit = workspace:FindPartOnRay(ray)"),
    ("Region3", "local parts = workspace:FindPartsInRegion3(region)"),
    ("LoadAnimation", "humanoid:LoadAnimation(anim)"),
    ("GetMouse", "local mouse = player:GetMouse()"),
    (":connect(", "part.Touched:connect(onTouch)"),
    ("Remove()", "part:Remove()"),
    ("game.Workspace", "local w = game.Workspace"),
    ("unpack", "local a, b = unpack(list)"),
    ("getfenv", "local env = getfenv()"),
    ("collectgarbage", 'local kb = collectgarbage("count")'),
    ("ContextActionService", 'ContextActionService:BindAction("Jump", onJump, false, Enum.KeyCode.Space)'),
    ("ReserveServerAsync", "local code = TeleportService:ReserveServerAsync(placeId)"),
    ("TeleportPartyAsync", "TeleportService:TeleportPartyAsync(placeId, players)"),
    ("SetPartCollisionGroup", 'PhysicsService:SetPartCollisionGroup(part, "Group")'),
]


def flagged(tool: list, sample: str, marker: str) -> bool:
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "sample.luau"
        path.write_text("--!strict\n" + sample + "\n")
        out = subprocess.run(tool + [str(path)], capture_output=True, text=True).stdout
        return marker in out


def main() -> int:
    tables = {
        "programming table": (PROG / "references" / "deprecated-apis.md").read_text(),
        "reviewer table": (REV / "references" / "deprecated-review.md").read_text(),
        "migration table": (MIG / "references" / "api-mapping.md").read_text(),
    }
    linter = [sys.executable, str(PROG / "scripts" / "lint_luau.py")]
    scanner = [sys.executable, str(REV / "scripts" / "scan_luau.py")]
    inventory = [sys.executable, str(MIG / "scripts" / "inventory.py")]
    problems = []
    for keyword, sample in APIS:
        for name, text in tables.items():
            if keyword not in text:
                problems.append(f"{name} does not mention {keyword}")
        if not flagged(linter, sample, "deprecated/banned"):
            problems.append(f"programming linter misses: {sample}")
        if not flagged(scanner, sample, "DEP"):
            problems.append(f"reviewer scanner misses: {sample}")
        if flagged(inventory, sample, "0 need work"):
            problems.append(f"migration inventory misses: {sample}")
    for problem in problems:
        print("DRIFT:", problem)
    if not problems:
        print(f"deprecated lists in sync ({len(APIS)} APIs)")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
