#!/usr/bin/env python3
"""Find Roblox APIs that do not exist: invented or misspelled services, classes, enum items,
methods, events, properties, and library functions.

Usage: python3 check_api.py FILE_OR_FOLDER [...]   (.lua/.luau, and lua blocks in .md)
Exit code 1 when something unknown is found.

A member is checked only where the class is certain: a variable from game:GetService, Instance.new,
or a type annotation. Everything else is left alone, so silence is not proof that an API exists.
The list is a snapshot (data/roblox_api.json, refreshed with update_api.py): for something newer
than it, the current Creator Docs decide.
"""
import difflib
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from lint_luau import blocks_of, without_comments  # noqa: E402

API = json.loads((Path(__file__).resolve().parent.parent / "data" / "roblox_api.json").read_text(encoding="utf-8"))
CLASSES, ENUMS = API["classes"], API["enums"]
LIBRARIES = {name: set(functions.split()) for name, functions in {
    "task": "spawn defer delay wait cancel synchronize desynchronize",
    "math": "abs acos asin atan atan2 ceil clamp cos cosh deg exp floor fmod frexp huge isfinite isinf isnan ldexp lerp log log10 map max min modf noise pi pow rad random randomseed round sign sin sinh sqrt tan tanh e phi sqrt2 tau nan",
    "table": "clear clone concat create find foreach foreachi freeze getn insert isfrozen maxn move pack remove sort unpack",
    "string": "byte char find format gmatch gsub len lower match pack packsize rep reverse split sub unpack upper",
    "coroutine": "close create isyieldable resume running status wrap yield",
    "os": "clock date difftime time",
    "utf8": "char charpattern codepoint codes graphemes len nfcnormalize nfdnormalize offset",
    "debug": "dumpcodesize getmemorycategory info profilebegin profileend resetmemorycategory setmemorycategory traceback",
}.items()}


def members(name: str, kind: str) -> set:
    found = set()
    while name in CLASSES:
        found |= set(CLASSES[name][kind])
        name = CLASSES[name]["super"]
    return found


def hint(word: str, options) -> str:
    close = difflib.get_close_matches(word, list(options), n=1, cutoff=0.6)
    return f"; did you mean {close[0]}?" if close else ""


def known_variables(code: str) -> dict:
    """Variable name -> class, only where every declaration of that name in the file agrees."""
    seen = {}
    for name, cls in re.findall(r"\b(?:local|const)\s+(\w+)[^=\n]*=\s*game:GetService\(\s*[\"'](\w+)[\"']\s*\)\s*(?:$|;|::|\n)", code):
        seen.setdefault(name, set()).add(cls)
    for name, cls in re.findall(r"\b(?:local|const)\s+(\w+)\s*=\s*Instance\.new\(\s*[\"'](\w+)[\"']", code):
        seen.setdefault(name, set()).add(cls)
    for name, cls in re.findall(r"[\s(,](\w+)\s*:\s*([A-Z]\w+)\b(?![.<?|&\w]|\s*[|&(])", code):
        seen.setdefault(name, set()).add(cls)
    own_types = set(re.findall(r"\btype\s+(\w+)", code))
    declared = {}
    for name in re.findall(r"\b(?:local|const)\s+(\w+)", code):
        declared[name] = declared.get(name, 0) + 1
    typed = {}
    for name in seen:
        typed[name] = len(re.findall(rf"\b(?:local|const)\s+{name}\s*(?::\s*[A-Z]\w+|=\s*(?:game:GetService|Instance\.new)\()", code))
    return {
        name: next(iter(found)) for name, found in seen.items()
        if len(found) == 1 and next(iter(found)) in CLASSES and next(iter(found)) not in own_types and declared.get(name, 0) <= typed[name]
        and not re.search(rf"\b{name}\s*:\s*IsA\s*\(|\b{name}\s*::", code)  # narrowed to another class
    }


def check(src: str) -> list:
    code, plain = without_comments(src), without_comments(src, keep_strings=False)
    problems = []

    def report(position: int, message: str):
        problems.append((code[:position].count("\n") + 1, message))

    services = [name for name, entry in CLASSES.items() if entry["service"]]
    for m in re.finditer(r"game:GetService\(\s*[\"'](\w+)[\"']", code):
        if m.group(1) not in CLASSES:
            report(m.start(), f"no service named {m.group(1)}{hint(m.group(1), services)}")
    for m in re.finditer(r"\bInstance\.new\(\s*[\"'](\w+)[\"']", code):
        if m.group(1) not in CLASSES:
            report(m.start(), f"no class named {m.group(1)}{hint(m.group(1), CLASSES)}")
        elif not CLASSES[m.group(1)]["creatable"]:
            report(m.start(), f"Instance.new cannot create a {m.group(1)}")
    for m in re.finditer(r"\bEnum\.(\w+)(?:\.(\w+))?", plain):
        kind, item = m.groups()
        if kind not in ENUMS:
            report(m.start(), f"no enum named Enum.{kind}{hint(kind, ENUMS)}")
        elif item and item not in ENUMS[kind] and item not in ("Name",):
            report(m.start(), f"no item {item} in Enum.{kind}{hint(item, ENUMS[kind])}")
    for library, functions in LIBRARIES.items():
        if re.search(rf"\b(?:local|const)\s+{library}\b", plain):
            continue
        for m in re.finditer(rf"(?<![\w.:]){library}\.(\w+)", plain):
            if m.group(1) not in functions:
                report(m.start(), f"{library}.{m.group(1)} does not exist{hint(m.group(1), functions)}")

    variables = known_variables(code)
    variables.setdefault("workspace", "Workspace")
    if not re.search(r"\b(?:local|const)\s+game\b", plain):
        variables.setdefault("game", "DataModel")
    created = set(re.findall(r"\b(?:local|const)\s+(\w+)\s*=\s*Instance\.new\(", plain))
    for name, cls in variables.items():
        if name == "workspace" and re.search(r"\b(?:local|const)\s+workspace\b", plain):
            continue
        methods, events = members(cls, "methods"), members(cls, "events")
        for m in re.finditer(rf"(?<![\w.:]){name}\s*:\s*([A-Za-z]\w*)\s*\(", plain):
            if m.group(1) not in methods:
                report(m.start(), f"{cls} has no method {m.group(1)}{hint(m.group(1), methods)}")
        for m in re.finditer(rf"(?<![\w.:]){name}\.(\w+)\s*:\s*(?:Connect|Once|ConnectParallel)\s*\(", plain):
            if m.group(1) not in events:
                report(m.start(), f"{cls} has no event {m.group(1)}{hint(m.group(1), events)}")
        if name in created:
            properties = members(cls, "properties")
            for m in re.finditer(rf"(?<![\w.:]){name}\.(\w+)\s*=(?!=)", plain):
                if m.group(1) not in properties:
                    report(m.start(), f"{cls} has no property {m.group(1)}{hint(m.group(1), properties)}")
    return sorted(set(problems))


def main(argv) -> int:
    files = []
    for arg in argv:
        path = Path(arg)
        files += sorted(p for p in path.rglob("*") if p.suffix in (".lua", ".luau", ".md")) if path.is_dir() else [path]
    count = 0
    for path in files:
        for name, src in blocks_of(path):
            for line, message in check(src):
                count += 1
                print(f"{name}:{line}  {message}")
    print(f"-- {count} unknown APIs in {len(files)} files")
    return 1 if count else 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1:]))
