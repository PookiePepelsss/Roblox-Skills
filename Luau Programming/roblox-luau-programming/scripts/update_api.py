#!/usr/bin/env python3
"""Rebuild data/roblox_api.json from a Roblox API dump.

Usage: python3 update_api.py API-Dump.json
Get the dump from github.com/MaximumADHD/Roblox-Client-Tracker (branch "roblox"), or from a Studio
install with `RobloxStudioBeta -API dump.json`. Members that game scripts cannot use are left out.
"""
import json
import sys
from pathlib import Path

USABLE = {"None", "PluginSecurity"}


def usable(member: dict) -> bool:
    security = member.get("Security", "None")
    if isinstance(security, dict):  # properties: reading is enough to count as existing
        security = security.get("Read", "None")
    return security in USABLE


def main(path: str):
    dump = json.loads(Path(path).read_text(encoding="utf-8"))
    classes = {}
    for entry in dump["Classes"]:
        members = {"Function": [], "Event": [], "Property": [], "Callback": []}
        for member in entry["Members"]:
            if usable(member):
                members[member["MemberType"]].append(member["Name"])
        tags = [tag for tag in entry.get("Tags", []) if isinstance(tag, str)]
        classes[entry["Name"]] = {
            "super": entry["Superclass"],
            "service": "Service" in tags,
            "creatable": "NotCreatable" not in tags,
            "methods": sorted(members["Function"]),
            "events": sorted(members["Event"]),
            "properties": sorted(members["Property"] + members["Callback"]),
        }
    enums = {entry["Name"]: sorted(
        {item["Name"] for item in entry["Items"]} | {old for item in entry["Items"] for old in item.get("LegacyNames", [])}
    ) for entry in dump["Enums"]}
    target = Path(__file__).resolve().parent.parent / "data" / "roblox_api.json"
    target.write_text(json.dumps({"classes": classes, "enums": enums}, separators=(",", ":"), sort_keys=True) + "\n", encoding="utf-8")
    print(f"{len(classes)} classes, {len(enums)} enums, {target.stat().st_size // 1024} KB")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
