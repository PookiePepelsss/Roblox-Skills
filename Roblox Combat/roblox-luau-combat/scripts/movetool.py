#!/usr/bin/env python3
"""See, check, and export whole combat moves: clip, effects, hitbox, and hit reaction together.

  python3 movetool.py video   Slash.json out.mp4 [Next.json ...] [--slow 3] [--blocked]
  python3 movetool.py preview Slash.json out.png [--frames 8]
  python3 movetool.py check   moves/*.json          faults, frame data, combos, stunlocks
  python3 movetool.py export  Moves.luau moves/*.json

Several moves after `video OUT` play as a combo, each starting at the previous one's cancel time.
Uses animtool.py and vfxtool.py from the roblox-luau-animation and roblox-luau-vfx skills; it
looks next to this skill, or pass --animation DIR and --vfx DIR.

Move JSON (seconds from the start of the move; studs; the attacker faces -Z):
{ "name": "SwordSlash1", "clip": "SwordSlash1", "input": "Light",
  "active": [0.26, 0.36],                 hitbox on, hitbox off
  "cancel": 0.46,                         from here the next move, a dash, or a block may start
  "hitbox": {"size": [6, 5, 5], "offset": [0, 0, -3.5]},       from HumanoidRootPart
  "damage": 10, "stun": 0.55, "push": 2, "hitStop": 0.05,
  "blockStun": 0.3, "guardDamage": 12, "guard": "normal",      normal | unblockable
  "lunge": {"from": 0.2, "to": 0.3, "distance": 2.5},
  "effects": [{"at": 0.2, "name": "SlashArc"}],                played at the attacker's feet
  "hit": {"effect": "HitSpark", "reaction": "HitFront", "shake": 0.2},
  "next": {"Light": "SwordSlash2", "Heavy": "SwordSlam"},      follow-ups
  "target": 4.5 }                          preview only: distance to the victim
"""
import argparse
import glob
import json
import math
import os
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent.parent


def sibling(name, override):
    options = [Path(override)] if override else [HERE.parent / name, *HERE.parent.parent.glob(f"*/{name}")]
    for option in options:
        if (option / "scripts").is_dir():
            return option
    sys.exit(f"Cannot find the {name} skill. Install it next to this one, or pass its folder.")


class Library:
    def __init__(self, animation, vfx):
        self.animation, self.vfx = sibling("roblox-luau-animation", animation), sibling("roblox-luau-vfx", vfx)
        sys.path[:0] = [str(self.animation / "scripts"), str(self.vfx / "scripts")]
        import animtool
        import vfxtool

        self.anim, self.fx = animtool, vfxtool
        self.clips, self.effects, self.particles = {}, {}, {}
        self.textures = None

    def clip(self, name):
        if name not in self.clips:
            path = self.animation / "assets" / "clips" / f"{name}.json"
            self.clips[name] = self.anim.load(name if os.path.exists(name) else path)
        return self.clips[name]

    def has(self, kind, name):
        folder = self.animation / "assets/clips" if kind == "clip" else self.vfx / "assets/effects"
        return os.path.exists(name) or (folder / f"{name}.json").exists()

    def effect(self, name):
        if name not in self.effects:
            path = self.vfx / "assets" / "effects" / f"{name}.json"
            self.effects[name] = self.fx.load(name if os.path.exists(name) else path)
            self.particles[name] = self.fx.simulate(self.effects[name])
        return self.effects[name], self.particles[name]


def striker(clip, world):
    """Points along the thing that hits: the held prop, or the clip's strike part, or a hand."""
    parts = {n: (r, p, s) for n, r, p, s in clip_parts(clip, world)}
    if "prop" in parts:
        r, p, size = parts["prop"]
        reach = np.array([0, 0, size[2] / 2])
        return [p + r @ (reach * k) for k in (-1, -0.33, 0.33, 1)]
    name = clip.data.get("strike") or max(("RightHand", "LeftHand"), key=lambda n: -parts[n][1][2] if n in parts else -99)
    return [parts[name][1] + np.array([0, 0, -0.5])]  # knuckles or toes, not the middle of the part


def clip_parts(clip, world):
    import animtool

    return animtool.clip_parts(clip, world)


# ---------------------------------------------------------------- checks


def check_move(move, library):
    notes = []
    start, stop = move["active"]
    if not library.has("clip", move["clip"]):
        print(f"{move['name']}: [fix] clip {move['clip']} does not exist")
        return True
    clip = library.clip(move["clip"])
    marker = next((m["t"] for m in clip.data.get("markers", []) if m["name"] in ("Hit", "Release")), None)
    if marker is None:
        notes.append("[check] the clip has no Hit marker; effects and hit stop need one")
    elif abs(marker - start) > 0.05:
        notes.append(f"[fix] sync: the hitbox opens at {start:.2f} s but the clip hits at {marker:.2f} s")
    if not start < stop <= move["cancel"] <= clip.length + 0.01:
        notes.append(f"[fix] order: need active start < active end <= cancel <= clip length ({clip.length:.2f} s)")
    for item in move.get("effects", []) + ([{"name": move["hit"]["effect"], "at": start}] if move.get("hit", {}).get("effect") else []):
        if not library.has("effect", item["name"]):
            notes.append(f"[fix] effect {item['name']} does not exist")
    reaction = move.get("hit", {}).get("reaction")
    if reaction and not library.has("clip", reaction):
        notes.append(f"[fix] reaction clip {reaction} does not exist")

    # Compare what players see (the weapon) with what hits them (the box).
    if not move.get("ranged"):
        size, offset = np.array(move["hitbox"]["size"], float), np.array(move["hitbox"]["offset"], float)
        front = -(offset[2] - size[2] / 2)
        reach, sideways = 0.0, 0.0
        for t in np.linspace(start - 0.02, stop, 14):
            for point in striker(clip, clip.world(max(0, t))):
                reach = max(reach, -point[2])
                if -point[2] > 1:
                    sideways = max(sideways, abs(point[0]))
        if front > reach + 1.8:
            notes.append(f"[check] phantom range: the box reaches {front:.1f} studs, the weapon only {reach:.1f}; hits will land on air")
        elif front < reach - 1.2:
            notes.append(f"[check] whiffs: the weapon reaches {reach:.1f} studs but the box stops at {front:.1f}; visible hits will miss")
    if start < 0.1 and move["damage"] > 8:
        notes.append(f"[check] {start:.2f} s of startup cannot be reacted to; keep damage low or add wind-up")

    recovery = move["cancel"] - stop
    on_hit = move["stun"] - (move["cancel"] - start)
    on_block = move.get("blockStun", 0) - (move["cancel"] - start)
    print(f"{move['name']}: " + ("clean" if not notes else ""))
    print(f"  startup {start * 1000:.0f} ms, active {(stop - start) * 1000:.0f} ms, recovery {recovery * 1000:.0f} ms, {move['damage']} damage, on hit {on_hit * 1000:+.0f} ms, on block {on_block * 1000:+.0f} ms")
    for note in notes:
        print("  " + note)
    if on_block > 0:
        print("  [check] pressure: positive on block means the defender never gets a turn")
        return any(n.startswith("[fix]") for n in notes)
    return any(n.startswith("[fix]") for n in notes)


def connected(by_name, start, goal):
    """True when `goal` can be reached from `start` by follow-ups (moves of one weapon)."""
    seen, queue = set(), [start]
    while queue:
        name = queue.pop()
        if name in seen or name not in by_name:
            continue
        seen.add(name)
        queue += by_name[name].get("next", {}).values()
    return goal in seen


def check_chains(moves, library):
    """Which follow-ups are guaranteed, and whether any route never lets the victim go."""
    by_name = {m["name"]: m for m in moves}
    guaranteed = {}
    bad = False
    print("follow-ups:")
    for move in moves:
        guaranteed[move["name"]] = []
        for button, name in move.get("next", {}).items():
            follow = by_name.get(name)
            if not follow:
                print(f"  [fix] {move['name']} leads to {name}, which is not in this set")
                bad = True
                continue
            gap = (move["cancel"] - move["active"][0]) + follow["active"][0] - move["stun"]
            if gap <= 0:
                guaranteed[move["name"]].append(name)
            print(f"  {move['name']} -{button}-> {name}: " + ("guaranteed" if gap <= 0 else f"victim gets {gap * 1000:.0f} ms to act"))

    # A combo can also loop by dropping it and starting over. Fighter only allows that once the
    # last move has fully recovered, so its stun must end before the opener can land.
    for move in moves:
        for opener in moves:
            button = opener.get("input")
            if not button or button in move.get("next", {}) or not connected(by_name, opener["name"], move["name"]):
                continue
            gap = library.clip(move["clip"]).length - move["active"][0] + opener["active"][0] - move["stun"]
            if gap <= 0:
                print(f"  [fix] infinite restart: {move['name']} stuns until {opener['name']} lands again ({gap * 1000:.0f} ms)")
                bad = True

    def walk(name, path):
        nonlocal bad
        if name in path:
            loop = path[path.index(name) :] + [name]
            print("  [fix] infinite stunlock: " + " -> ".join(loop))
            bad = True
            return
        for follow in guaranteed.get(name, []):
            walk(follow, path + [name])

    ends = {n for m in moves for n in m.get("next", {}).values()}
    for move in moves:
        if move["name"] not in ends:
            walk(move["name"], [])
    best = {}

    def route(name, seen):
        options = [route(f, seen | {name}) for f in guaranteed.get(name, []) if f not in seen]
        damage, names = max(options, default=(0, []))
        return by_name[name]["damage"] + damage, [name] + names

    for move in moves:
        if move["name"] not in ends:
            best[move["name"]] = route(move["name"], frozenset())
    for damage, names in best.values():
        flag = "  [check] over half of a 100 health bar without a chance to respond" if damage > 50 else ""
        print(f"  best guaranteed route: {' > '.join(names)} = {damage} damage before scaling{flag}")
    return bad


# ---------------------------------------------------------------- picture


class Blend:
    """One clip fading into the next, as AnimationTracks do."""

    def __init__(self, before, before_time, after, weight):
        self.before, self.before_time, self.after, self.weight = before, before_time, after, weight
        self.data, self.rig, self.length = after.data, after.rig, after.length

    def pose(self, t):
        a, b, w = self.before.pose(self.before_time), self.after.pose(t), self.weight
        rest = (np.eye(3), np.zeros(3))
        out = {}
        for name in {**a, **b}:
            (turn_a, shift_a), (turn_b, shift_b) = a.get(name, rest), b.get(name, rest)
            u, _, v = np.linalg.svd(turn_a * (1 - w) + turn_b * w)
            out[name] = (u @ v, np.asarray(shift_a) * (1 - w) + np.asarray(shift_b) * w)
        return out

    def world(self, t):
        import animtool

        return animtool.Clip.world(self, t)


FADE = 0.09  # seconds; the same fade CombatClient's examples use


class Scene:
    """Plays moves in order on an attacker and a victim and draws any moment of it."""

    def __init__(self, moves, library, blocked, show_box):
        self.library, self.moves, self.blocked, self.show_box = library, moves, blocked, show_box
        self.distance = moves[0].get("target", 4.5)
        self.segments, clock, travelled, pushed = [], 0.0, 0.0, 0.0
        for index, move in enumerate(moves):
            last = index == len(moves) - 1
            stop = move.get("hitStop", 0.05)
            self.segments.append(dict(move=move, start=clock, stop=stop, from_z=travelled, victim_z=pushed))
            clock += (library.clip(move["clip"]).length if last else move["cancel"]) + stop
            travelled = min(travelled + move.get("lunge", {}).get("distance", 0), max(travelled, self.distance + pushed - 2.4))
            pushed += move.get("push", 0) * (0.5 if blocked else 1)
        final = moves[-1]
        reaction = library.clip(final["hit"]["reaction"]).length if final.get("hit", {}).get("reaction") and not blocked else 0
        self.length = max(clock, self.segments[-1]["start"] + final["active"][0] + final.get("hitStop", 0.05) + max(reaction, 0.4)) + 0.25
        if library.textures is None:
            library.textures = {k: v.astype(np.float32) for k, v in library.fx.make_textures().items()}

    def state(self, t):
        segment = [s for s in self.segments if s["start"] <= t][-1]
        move, local = segment["move"], t - segment["start"]
        hit = move["active"][0]
        frozen = min(max(local - hit, 0), segment["stop"])
        return segment, move, local - frozen, frozen > 0 and local < hit + segment["stop"]

    def travel(self, segment, move, local):
        lunge = move.get("lunge")
        if not lunge:
            return segment["from_z"]
        u = min(1, max(0, (local - lunge["from"]) / max(lunge["to"] - lunge["from"], 1e-3)))
        # Bodies collide, so a lunge stops in front of the victim instead of passing through.
        reach = max(segment["from_z"], self.distance + segment["victim_z"] - 2.4)
        return min(segment["from_z"] + lunge["distance"] * u * (2 - u), reach)

    def victim(self, t):
        """(clip, clip time, distance pushed, flash)"""
        clip, at, pushed, flash = self.library.clip("Block" if self.blocked else "Idle"), t, 0.0, 0.0
        for segment in self.segments:
            move = segment["move"]
            since = t - segment["start"] - move["active"][0]
            if since < 0:
                break
            flash = max(0.0, 1 - since / 0.1)
            moving = max(0.0, since - segment["stop"])
            u = min(1, moving / 0.22)
            pushed = segment["victim_z"] + move.get("push", 0) * (0.5 if self.blocked else 1) * u * (2 - u)
            reaction = move.get("hit", {}).get("reaction")
            if reaction and not self.blocked:
                clip = self.library.clip(reaction)
                at = min(moving + 0.02, clip.length)
        return clip, at % clip.length if clip.loop else at, pushed, flash

    def draw(self, t, width, height):
        fx = self.library.fx
        segment, move, local, frozen = self.state(t)
        clip = self.library.clip(move["clip"])
        attacker_z = -self.travel(segment, move, local)
        victim_clip, victim_time, pushed, flash = self.victim(t)
        victim_z = -self.distance - pushed
        middle = (attacker_z + victim_z) / 2
        spread = max(9.5, abs(attacker_z - victim_z) + 5.5)
        eye, look = np.array([spread * 1.25, 5.2, middle + spread * 0.35]), np.array([0, 2.6, middle])
        camera = fx.Camera(eye, look, width, height, 46)
        image, _ = fx.backdrop(camera, width, height, False)

        faces = []
        attacker_time = min(max(local, 0), clip.length)
        index = self.segments.index(segment)
        ready = self.library.clip("SwordIdle" if clip.data.get("prop") else "Block")
        if local < FADE:
            before = self.segments[index - 1]["move"] if index else None
            earlier = self.library.clip(before["clip"]) if before else ready
            clip = Blend(earlier, before["cancel"] if before else 0, clip, max(local, 0) / FADE)
        elif local > clip.length - 0.12 and index == len(self.segments) - 1:
            clip = Blend(clip, attacker_time, ready, min(1, (local - clip.length + 0.12) / 0.2))
        self.collect(faces, camera, clip_parts(clip, clip.world(attacker_time)), np.eye(3), np.array([0, 0, attacker_z]), None, 0)
        turn = np.diag([-1.0, 1.0, -1.0])  # the victim faces the attacker
        self.collect(faces, camera, clip_parts(victim_clip, victim_clip.world(victim_time)), turn, np.array([0, 0, victim_z]), (0.78, 0.33, 0.33), flash)
        import cv2

        for _, polygon, color in sorted(faces, key=lambda f: -f[0]):
            points = (np.array(polygon) * 16).astype(np.int32)
            cv2.fillConvexPoly(image, points, color, cv2.LINE_AA, 4)
            cv2.polylines(image, [points], True, [c * 0.5 for c in color], 1, cv2.LINE_AA, 4)

        for played in self.segments:
            shift = played["stop"]
            begin, hit = played["start"], played["move"]["active"][0]
            for item in played["move"].get("effects", []):
                at = begin + item["at"] + (shift if item["at"] > hit else 0)
                z = -self.travel(played, played["move"], item["at"])
                self.effect(image, eye, look, item["name"], t - at, np.array([0, 0, z]) + np.array(item.get("offset", [0, 0, 0]), float), width, height)
            spark = played["move"].get("hit", {}).get("effect")
            if spark:
                z = -self.distance - played["victim_z"] + 0.6
                self.effect(image, eye, look, spark, t - begin - hit, np.array([0, 0, z]), width, height)
        result = fx.develop(image)

        start, stop = move["active"]
        if self.show_box and (start <= local < stop or frozen):
            size, offset = np.array(move["hitbox"]["size"], float) / 2, np.array(move["hitbox"]["offset"], float) + [0, 3, attacker_z]
            corner = lambda a, b, c: tuple(int(v) for v in camera.project(offset + size * [a, b, c])[:2])
            signs = (-1, 1)
            for a in signs:
                for b in signs:
                    for p, q in ((corner(a, b, -1), corner(a, b, 1)), (corner(a, -1, b), corner(a, 1, b)), (corner(-1, a, b), corner(1, a, b))):
                        cv2.line(result, p, q, (255, 70, 70), 1, cv2.LINE_AA)
        phase = "HIT STOP" if frozen else "startup" if local < start else "ACTIVE" if local < stop else "recovery" if local < move["cancel"] else "can cancel"
        cv2.putText(result, f"{move['name']}  {t:.2f}s  {phase}", (8, 18), cv2.FONT_HERSHEY_SIMPLEX, 0.48, (240, 240, 240), 1, cv2.LINE_AA)
        return result

    def effect(self, image, eye, look, name, age, origin, width, height):
        effect, particles = self.library.effect(name)
        if 0 <= age <= effect["duration"]:
            fx = self.library.fx
            fx.draw_effect(image, fx.Camera(eye - origin, look - origin, width, height, 46), effect, particles, self.library.textures, age)

    def collect(self, faces, camera, parts, turn, origin, tint, flash):
        colors = {"Right": (0.96, 0.55, 0.31), "Left": (0.35, 0.61, 0.92), "Head": (0.96, 0.84, 0.59)}
        light = np.array([0.45, 0.8, 0.35])
        for name, rotation, position, dims in parts:
            shrink = 1.0 if name == "prop" else 0.88
            half = np.array(dims, float) / 2 * [shrink, 1, shrink]
            r, p = turn @ rotation, turn @ np.asarray(position) + origin
            side = next((s for s in colors if name.startswith(s)), None)
            base = np.array((0.85, 0.87, 0.92) if name == "prop" else tint if tint and side != "Head" else colors.get(side, (0.72, 0.72, 0.76)))
            base = base * 0.62 * (1 - flash) + np.array([1.6, 1.6, 1.6]) * flash
            for axis in range(3):
                for sign in (-1, 1):
                    normal = r[:, axis] * sign
                    center = p + normal * half[axis]
                    if normal @ (camera.eye - center) <= 0:
                        continue
                    u, v = [i for i in range(3) if i != axis]
                    polygon = []
                    for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                        x, y, _ = camera.project(center + r[:, u] * half[u] * a + r[:, v] * half[v] * b)
                        polygon.append((x, y))
                    shade = 0.45 + 0.55 * max(0, normal @ light)
                    if name == "Head" and axis == 2 and sign == -1:
                        shade *= 1.35  # the face, so you can see where they look
                    faces.append((np.linalg.norm(center - camera.eye), polygon, (base * shade).tolist()))


# ---------------------------------------------------------------- export


def luau(value):
    if isinstance(value, bool):
        return str(value).lower()
    if isinstance(value, (int, float)):
        return f"{value:g}"
    if isinstance(value, str):
        return json.dumps(value)
    if isinstance(value, list):
        return "{ " + ", ".join(luau(v) for v in value) + " }" if value else "{}"
    return "{ " + ", ".join(f"{k} = {luau(v)}" for k, v in value.items()) + " }" if value else "{}"


def vector(v):
    return "Vector3.new(" + ", ".join(f"{x:g}" for x in v) + ")"


def export(out, moves, library):
    lines = [
        "--!strict",
        "-- Generated by scripts/movetool.py from assets/moves/*.json. Edit the JSON, not this file.",
        "-- Server and client read the same table, so hit timing and visuals cannot drift apart.",
        "",
        "local Fighter = require(script.Parent.Fighter)",
        "",
        "local moves: { [string]: Fighter.Move } = {",
    ]
    for m in moves:
        hit = m.get("hit", {})
        lines += [
            f"\t{m['name']} = {{",
            f'\t\tname = "{m["name"]}",',
            f'\t\tclip = "{m["clip"]}",',
            f"\t\tactiveFrom = {m['active'][0]:g},",
            f"\t\tactiveTo = {m['active'][1]:g},",
            f"\t\tcancel = {m['cancel']:g},",
            f"\t\tlength = {library.clip(m['clip']).length:g},",
            f"\t\tboxSize = {vector(m['hitbox']['size'])},",
            f"\t\tboxOffset = {vector(m['hitbox']['offset'])},",
            f"\t\tdamage = {m['damage']:g},",
            f"\t\tstun = {m['stun']:g},",
            f"\t\tpush = {m.get('push', 0):g},",
            f"\t\thitStop = {m.get('hitStop', 0.05):g},",
            f"\t\tblockStun = {m.get('blockStun', 0.2):g},",
            f"\t\tguardDamage = {m.get('guardDamage', m['damage']):g},",
            f"\t\tunblockable = {luau(m.get('guard') == 'unblockable')},",
        ]
        if m.get("lunge"):
            lines.append(f"\t\tlunge = {luau(m['lunge']).replace('from =', 'startAt =').replace('to =', 'endAt =')},")
        lines += [
            f"\t\teffects = {luau([{k: v for k, v in e.items()} for e in m.get('effects', [])])},",
            f"\t\thitEffect = {luau(hit.get('effect', ''))},",
            f"\t\treaction = {luau(hit.get('reaction', ''))},",
            f"\t\tshake = {hit.get('shake', 0):g},",
            f"\t\tnext = {luau(m.get('next', {}))},",
            "\t},",
        ]
    openers = {}
    for m in moves:
        if m.get("input"):
            if m["input"] in openers:
                sys.exit(f"{openers[m['input']]} and {m['name']} both open with {m['input']}; export each weapon to its own file")
            openers[m["input"]] = m["name"]
    lines += ["}", "", "-- The move each button starts when no combo is running.", f"local openers: {{ [string]: string }} = {luau(openers)}", "", "return table.freeze({ moves = moves, openers = openers })", ""]
    with open(out, "w") as handle:
        handle.write("\n".join(lines))
    print(f"wrote {out}: {len(moves)} moves, openers {openers}")


def load(paths):
    moves = []
    for path in paths:
        with open(path) as handle:
            moves.append(json.load(handle))
    return moves


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("video", "preview"):
        p = commands.add_parser(name)
        p.add_argument("move")
        p.add_argument("out")
        p.add_argument("followups", nargs="*")
        p.add_argument("--slow", type=float, default=3)
        p.add_argument("--frames", type=int, default=8)
        p.add_argument("--blocked", action="store_true")
        p.add_argument("--no-hitbox", action="store_true")
    p = commands.add_parser("check")
    p.add_argument("moves", nargs="+")
    p = commands.add_parser("export")
    p.add_argument("out")
    p.add_argument("moves", nargs="+")
    for p in commands.choices.values():
        p.add_argument("--animation")
        p.add_argument("--vfx")
    args = parser.parse_args()
    library = Library(args.animation, args.vfx)
    if args.command in ("video", "preview"):
        moves = load([args.move, *args.followups])
        scene = Scene(moves, library, args.blocked, not args.no_hitbox)
        if args.command == "video":
            fps = 30
            count = int(scene.length * args.slow * fps)
            library.fx.save_video(args.out, (scene.draw(i / fps / args.slow, 640, 400) for i in range(count)), fps)
            print(f"wrote {args.out}: {' > '.join(m['name'] for m in moves)}, {count / fps:.1f} s at {1 / args.slow:g}x speed")
        else:
            import cv2

            times = [scene.length * i / args.frames for i in range(args.frames)]
            cells = [scene.draw(t, 400, 280) for t in times]
            while len(cells) % 4:
                cells.append(np.zeros_like(cells[0]))
            cv2.imwrite(args.out, np.vstack([np.hstack(cells[i : i + 4]) for i in range(0, len(cells), 4)])[..., ::-1])
            print(f"wrote {args.out}: {args.frames} frames over {scene.length:.2f} s")
    else:
        moves = load(sorted(args.moves))
        if args.command == "check":
            failed = [check_move(m, library) for m in moves]
            sys.exit(1 if check_chains(moves, library) or any(failed) else 0)
        export(args.out, moves, library)


if __name__ == "__main__":
    main()
