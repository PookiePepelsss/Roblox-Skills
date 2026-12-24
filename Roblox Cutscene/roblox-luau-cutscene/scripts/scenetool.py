#!/usr/bin/env python3
"""Preview, check and export a fight scene described as data.

  python3 scenetool.py sheet  scene.json out.png [--from 7 --to 12 --frames 24] [--at 7.43,9.06]
  python3 scenetool.py video  scene.json out.mp4 [--from 0 --to 12]
  python3 scenetool.py check  scene.json
  python3 scenetool.py export scene.json out_dir/

scene.json (all times are story seconds; see references/scene-format.md):
  clips    folders to load clip JSON from, relative to the scene file
  time     {"stops": [[at, hold], ...], "slow": [[from, to, rate], ...]}
  actors   name -> clips [[t, clip, fade, from, rate]], x, y, tilt, face curves, sword [[t, state]]
  camera   x, y, width, roll curves
  hits     [[t, attacker, victim, limb]]  contact moments, used by check
  events   [{"t", "do", ...}]             effects, sounds, light: the game's director runs these
A curve is [[t, value, ease], ...]; ease names how the value arrives: linear, in, out, inout, hold.
"""
import argparse
import bisect
import json
import math
import subprocess
import sys
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve()
for base in (HERE.parents[2], HERE.parents[3]):
    for found in base.glob("**/roblox-luau-animation/scripts/animtool.py"):
        sys.path.insert(0, str(found.parent))
        break
import animtool as anim

EASES = {
    "linear": lambda u: u, "in": lambda u: u**3, "out": lambda u: 1 - (1 - u) ** 3,
    "inout": lambda u: u * u * (3 - 2 * u), "hold": lambda u: 0.0 if u < 1 else 1.0,
    "quad": lambda u: u * u, "rise": lambda u: 1 - (1 - u) ** 2,
}


def curve(keys, t):
    i = bisect.bisect_right([k[0] for k in keys], t)
    if i == 0:
        return keys[0][1]
    if i == len(keys):
        return keys[-1][1]
    a, b = keys[i - 1], keys[i]
    u = (t - a[0]) / (b[0] - a[0])
    return a[1] + (b[1] - a[1]) * EASES[b[2] if len(b) > 2 else "inout"](u)


def time_map(scene):
    """[[real, story], ...]: hit stops hold the story still, slow parts stretch it."""
    stops = {round(a, 4): h for a, h in scene["time"].get("stops", [])}
    slow = scene["time"].get("slow", [])
    marks = sorted({0.0, scene["length"], *stops, *(v for s in slow for v in s[:2])})
    real, out = 0.0, []
    for i, m in enumerate(marks):
        out.append([round(real, 4), m])
        if m in stops:
            real += stops[m]
            out.append([round(real, 4), m])
        if i + 1 < len(marks):
            middle = (m + marks[i + 1]) / 2
            rate = next((r for a, b, r in slow if a <= middle < b), 1.0)
            real += (marks[i + 1] - m) / rate
    return out


def story_at(mapping, real):
    i = bisect.bisect_right([m[0] for m in mapping], real)
    if i >= len(mapping):
        return mapping[-1][1]
    (r0, s0), (r1, s1) = mapping[i - 1], mapping[i]
    return s0 + (s1 - s0) * (real - r0) / max(r1 - r0, 1e-9)


class Actor:
    def __init__(self, data, clips):
        self.data, self.clips = data, clips
        self.entries = [(e + [0.12, 0, 1][len(e) - 2 :])[:5] for e in data["clips"]]

    def pose(self, t):
        i = max(0, bisect.bisect_right([e[0] for e in self.entries], t) - 1)
        at, name, fade, begin, rate = self.entries[i]
        clip = self.clips[name]
        local = begin + (t - at) * rate
        local = local % clip.length if clip.loop else min(max(local, 0), clip.length)
        pose = clip.pose(local)
        weight = 1 if i == 0 or fade <= 0 else min(1, (t - at) / fade)
        if weight < 1:
            before = Actor.__new__(Actor)
            before.clips, before.entries = self.clips, self.entries[:i]
            old = before.pose(t)
            rest = (np.eye(3), np.zeros(3))
            mixed = {}
            for k in {**old, **pose}:
                (ra, pa), (rb, pb) = old.get(k, rest), pose.get(k, rest)
                mixed[k] = (ra @ anim.part_turn(ra.T @ rb, weight), np.asarray(pa) * (1 - weight) + np.asarray(pb) * weight)
            pose = mixed
        return pose

    def root(self, t):
        """Scene placement of the point under the character: rotation, position."""
        d = self.data
        face = curve(d["face"], t)
        turn = anim.ry(math.radians(-90 * face))
        tilt = curve(d.get("tilt", [[0, 0]]), t)
        spin = anim.rz(math.radians(tilt))
        pivot = np.array([0, 2.6, 0])
        place = np.array([curve(d["x"], t), curve(d.get("y", [[0, 0]]), t), curve(d.get("z", [[0, 0]]), t)], float)
        return spin @ turn, place + pivot - spin @ pivot

    def world(self, t):
        pose = self.pose(t)
        rig = anim.RIGS["R15"]
        turn, place = self.root(t)
        placed = {"HumanoidRootPart": (turn, place + turn @ np.array([0, 3.0, 0]))}
        for name in ORDER:
            parent, a, b, _ = rig[name]
            pr, pp = placed[parent]
            r, offset = pose.get(name, (np.eye(3), np.zeros(3)))
            rotation = pr @ r
            placed[name] = (rotation, pp + pr @ (np.array(a, float) + offset) - rotation @ np.array(b, float))
        return placed


def ordered(rig):
    done, out = {"HumanoidRootPart"}, []
    while len(out) < len(rig):
        for name, (parent, *_) in rig.items():
            if name not in done and parent in done:
                done.add(name)
                out.append(name)
    return out


ORDER = ordered(anim.RIGS["R15"])


class Scene:
    def __init__(self, path):
        self.path = Path(path)
        self.data = json.loads(self.path.read_text())
        self.clips = {}
        for folder in self.data["clips"]:
            folder = (self.path.parent / folder).resolve()
            for f in folder.glob("*.json"):
                self.clips.setdefault(f.stem, anim.load(str(f)))
        used = {e[1] for a in self.data["actors"].values() for e in a["clips"]}
        missing = used - set(self.clips)
        if missing:
            sys.exit(f"missing clips: {', '.join(sorted(missing))}")
        self.used = sorted(used)
        self.actors = {n: Actor(a, self.clips) for n, a in self.data["actors"].items()}
        self.map = time_map(self.data)
        self.real_length = self.map[-1][0]

    def draw(self, t, w, h):
        import cv2

        cam = self.data["camera"]
        cx, cy, half = curve(cam["x"], t), curve(cam["y"], t), curve(cam["width"], t)
        roll = math.radians(curve(cam.get("roll", [[0, 0]]), t))
        k = w / 2 / half
        image = np.full((h, w, 3), (52, 36, 30), np.uint8)

        def flat(p):
            x, y = (p[0] - cx) * k, (p[1] - cy) * k
            return w / 2 + x * math.cos(roll) - y * math.sin(roll), h / 2 - x * math.sin(roll) - y * math.cos(roll)

        ground = np.array([flat((cx - 400, 0)), flat((cx + 400, 0)), flat((cx + 400, -200)), flat((cx - 400, -200))])
        cv2.fillPoly(image, [np.int32(ground)], (30, 26, 24))
        for x in range(int(cx - half * 1.3) // 5 * 5, int(cx + half * 1.3) + 5, 5):
            a, b = flat((x, 0)), flat((x, -0.5 if x % 10 else -1.2))
            cv2.line(image, tuple(map(int, a)), tuple(map(int, b)), (90, 80, 76), 1, cv2.LINE_AA)
        for x, height in self.data.get("pillars", []):
            broken = next((e["t"] for e in self.data["events"] if e["do"] == "break" and e.get("x") == x), 1e9)
            top = height if t < broken else 2
            cv2.fillPoly(image, [np.int32([flat((x - 2, 0)), flat((x + 2, 0)), flat((x + 2, top)), flat((x - 2, top))])], (74, 60, 56))
        faces = []
        tones = {"hero": ((245, 200, 130), (200, 140, 70)), "rival": ((80, 80, 230), (45, 45, 150))}
        for index, (name, actor) in enumerate(self.actors.items()):
            near, far = list(tones.values())[index % 2]
            world = actor.world(t)
            parts = [(n, *world[n], anim.RIGS["R15"][n][3]) for n in ORDER]
            sword = [s for s in actor.data.get("sword", []) if s[0] <= t]
            if sword and sword[-1][1] == "hand":
                r, p = world["RightHand"]
                parts.append(("prop", r, p + r @ np.array([0, -0.15, -1.75]), (0.2, 0.36, 3.9)))
            for n, r, p, dims in parts:
                half_size = np.array(dims) / 2 * (1 if n == "prop" else 0.86)
                tone = (250, 250, 250) if n == "prop" else far if n.startswith("Left") else near
                if n == "Head":
                    tone = tuple(min(255, c + 40) for c in near)
                for axis in range(3):
                    for sign in (-1, 1):
                        normal = r[:, axis] * sign
                        if normal[2] <= 0:
                            continue
                        u, v = [i for i in range(3) if i != axis]
                        center = p + normal * half_size[axis]
                        corners = [center + r[:, u] * half_size[u] * a + r[:, v] * half_size[v] * b for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
                        shade = 0.45 + 0.55 * max(0, normal @ np.array([-0.2, 0.7, 0.68]))
                        if n == "Head" and axis == 2 and sign == -1:
                            shade = 1.2
                        faces.append((center[2], [flat(c) for c in corners], [min(255, c * shade) for c in tone]))
        for _, polygon, color in sorted(faces, key=lambda f: f[0]):
            points = np.int32(np.array(polygon) * 16)
            cv2.fillConvexPoly(image, points, color, cv2.LINE_AA, 4)
            cv2.polylines(image, [points], True, [c * 0.4 for c in color], 1, cv2.LINE_AA, 4)
        row = 0
        for e in self.data["events"]:
            age = t - e["t"]
            if 0 <= age < 0.25:
                x = e.get("x", 0)
                if e.get("on"):
                    r, p = self.actors[e["on"]].world(e["t"])[e.get("part", "UpperTorso")]
                    point = flat(p)
                elif "x" in e:
                    point = flat((x, e.get("y", 0.2)))
                else:
                    point = None
                if point and age < 0.12:
                    cv2.circle(image, tuple(map(int, point)), int((6 + age * 160) * k / 18), (120, 240, 255), 2, cv2.LINE_AA)
                cv2.putText(image, e["do"] + (" " + str(e.get("name", "")) if e.get("name") else ""), (6, 34 + 14 * row), cv2.FONT_HERSHEY_SIMPLEX, 0.4, (120, 220, 255), 1, cv2.LINE_AA)
                row += 1
        cv2.putText(image, f"{t:.2f}", (6, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (255, 255, 255), 1, cv2.LINE_AA)
        return image


def check(scene):
    bad = False
    print(f"{scene.real_length:.1f} s on screen, {scene.data['length']:.1f} s of story, {len(scene.used)} clips")
    for t, attacker, victim, limb in scene.data["hits"]:
        a, v = scene.actors[attacker].world(t), scene.actors[victim].world(t)
        r, tip = a["RightHand" if limb == "sword" else limb]
        points = [tip + r @ np.array([0, -0.15, -d]) for d in np.linspace(0.3, 3.6, 8)] if limb == "sword" else [tip]
        gap = min(np.linalg.norm((v[n][1] - p)[:2]) for p in points for n in ("Head", "UpperTorso", "LowerTorso"))
        note = "ok" if gap < 1.7 else "[fix] misses"
        depth = min((v["UpperTorso"][1] - p)[0] * np.sign(v["UpperTorso"][1][0] - a["UpperTorso"][1][0]) for p in points)
        if limb != "sword" and depth < -0.5:
            note = "[fix] goes through the victim"
        bad |= note != "ok"
        print(f"  {t:6.2f} {attacker} {limb:10} gap {gap:.2f} depth {depth:+.2f} {note}")
    for name, actor in scene.actors.items():
        x = np.array([curve(actor.data["x"], t) for t in np.arange(0, scene.data["length"], 1 / 60)])
        jump = np.abs(np.diff(x)).max() * 60
        print(f"  {name}: fastest move {jump:.0f} studs/s")
    return bad


def number(v):
    return f"{v:.3f}".rstrip("0").rstrip(".") if isinstance(v, float) else str(v)


def luau(v):
    if isinstance(v, bool):
        return str(v).lower()
    if isinstance(v, (int, float)):
        return number(v)
    if isinstance(v, str):
        return json.dumps(v)
    if isinstance(v, list):
        return "{" + ",".join(map(luau, v)) + "}"
    return "{" + ",".join(f"[{json.dumps(k)}]={luau(x)}" for k, x in v.items()) + "}"


def export(scene, out):
    out = Path(out)
    lines = ["-- Generated by scenetool.py. Edit scene.json, not this file.", "return {"]
    for key in ("length", "actors", "camera", "events"):
        lines.append(f"\t{key} = {luau(scene.data[key])},")
    lines.append(f"\tmap = {luau(scene.map)},")
    lines.append("}")
    (out / "SceneData.luau").write_text("\n".join(lines) + "\n")
    lines = ["-- Generated by scenetool.py: baked clips, degrees and studs.", "return {"]
    for name in scene.used:
        clip = scene.clips[name]
        tracks = {n: [[round(r[0], 3), *(round(math.degrees(v), 1) for v in r[1:4]), *((round(v, 3) for v in r[4:]) if any(abs(v) > 5e-4 for q in rows for v in q[4:]) else ())] for r in rows] for n, rows in anim.bake(clip, 1.2, 60).items()}
        lines.append(f"\t{name} = {{ length = {clip.length:.4g}, loop = {luau(clip.loop)}, tracks = {luau(tracks)} }},")
    lines.append("}")
    (out / "SceneClips.luau").write_text("\n".join(lines) + "\n")
    print(f"exported {len(scene.used)} clips, {len(scene.data['events'])} events")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("command", choices=("sheet", "video", "check", "export"))
    p.add_argument("scene")
    p.add_argument("out", nargs="?")
    p.add_argument("--from", dest="start", type=float, default=0)
    p.add_argument("--to", type=float)
    p.add_argument("--frames", type=int, default=24)
    p.add_argument("--at")
    p.add_argument("--columns", type=int, default=6)
    a = p.parse_args()
    scene = Scene(a.scene)
    end = a.to or scene.data["length"]
    if a.command == "check":
        sys.exit(1 if check(scene) else 0)
    if a.command == "export":
        return export(scene, a.out)
    import cv2

    if a.command == "sheet":
        times = [float(v) for v in a.at.split(",")] if a.at else np.linspace(a.start, end, a.frames)
        cells = [scene.draw(t, 400, 225) for t in times]
        while len(cells) % a.columns:
            cells.append(np.zeros_like(cells[0]))
        cv2.imwrite(a.out, np.vstack([np.hstack(cells[i : i + a.columns]) for i in range(0, len(cells), a.columns)]))
        return
    real = lambda story: next(r0 + (story - s0) * (r1 - r0) / max(s1 - s0, 1e-9) for (r0, s0), (r1, s1) in zip(scene.map, scene.map[1:]) if s1 >= story and s1 > s0)
    first, last = real(a.start), real(end)
    encoder = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "bgr24", "-s", "960x540", "-r", "30", "-i", "-", "-c:v", "libx264", "-crf", "21", "-pix_fmt", "yuv420p", "-movflags", "+faststart", a.out], stdin=subprocess.PIPE)
    for i in range(int((last - first) * 30)):
        encoder.stdin.write(scene.draw(story_at(scene.map, first + i / 30), 960, 540).tobytes())
    encoder.stdin.close()
    encoder.wait()
    print(f"wrote {a.out}: {last - first:.1f} s")


if __name__ == "__main__":
    main()
