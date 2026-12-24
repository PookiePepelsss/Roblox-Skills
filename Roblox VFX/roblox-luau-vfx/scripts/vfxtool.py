#!/usr/bin/env python3
"""Preview, check, and export VFX data without Studio.

  python3 vfxtool.py preview effect.json out.png [--frames 8] [--light] [--times 0.05,0.1,0.3]
  python3 vfxtool.py video   effect.json out.mp4 [--slow 4] [--light]      (.gif also works)
  python3 vfxtool.py check   effect.json [more.json ...]
  python3 vfxtool.py export  Effects.luau effect.json [more.json ...]

The preview simulates emitters, arcs, and bolts with stand-in textures and approximate bloom.
Trust it for timing, scale, direction, color, and readability; judge texture detail and the
beta "churn" look in Studio. The grey block is a 5-stud character standing 5 studs away.

Effect JSON mirrors VfxBuilder.Data. Textures are roles: glow, star, smoke, fire, ring (built-in
Studio textures), or an "rbxassetid://..." the user supplied. Colors are "#rrggbb" stops.
"""
import argparse
import json
import os
import subprocess
import shutil
import math
import sys

import cv2
import numpy as np

TEXTURES = {
    "glow": "explosion01_implosion_main",
    "star": "sparkles_main",
    "smoke": "smoke_main",
    "fire": "fire_main",
    "ring": "explosion01_shockwave_main",
}


def rgb(text):
    return [int(text[i : i + 2], 16) for i in (1, 3, 5)]


def sample(keys, u):
    for (t0, *a), (t1, *b) in zip(keys, keys[1:]):
        if u <= t1:
            k = (u - t0) / max(t1 - t0, 1e-6)
            return np.array(a[:3], float) * (1 - k) + np.array(b[:3], float) * k
    return np.array(keys[-1][1:4], float)


def color_keys(data):
    return [[t, *rgb(c)] for t, c in data["color"]]


def blobs(size, cells, seed):
    rng = np.random.default_rng(seed)
    out = np.zeros((size, size), np.float32)
    for octave in range(4):
        n = cells * 2**octave
        out += cv2.resize(rng.random((n, n), np.float32), (size, size), interpolation=cv2.INTER_CUBIC) / 2**octave
    return (out - out.min()) / (out.max() - out.min())


def make_textures():
    n = 96
    y, x = np.mgrid[-1 : 1 : n * 1j, -1 : 1 : n * 1j].astype(np.float32)
    r = np.sqrt(x * x + y * y)
    edge = np.clip((1 - r) * 4, 0, 1)
    star = np.exp(-(r**2) * 14) + 0.8 * (np.exp(-np.abs(x) * 45 - np.abs(y) * 3) + np.exp(-np.abs(y) * 45 - np.abs(x) * 3))
    noise = blobs(n, 5, 3)
    smoke = np.clip((0.85 - r + (noise - 0.5) * 0.7) * 3, 0, 1) * (0.55 + 0.45 * noise)
    wisps = np.clip(1 - np.abs(blobs(n, 6, 8) - 0.5) * 9, 0, 1) * np.clip((0.9 - r) * 2.5, 0, 1)
    ring = np.exp(-(((r - 0.45) / 0.1) ** 2))
    glow = np.exp(-(r**2) * 9)
    return {"glow": glow * edge, "star": np.clip(star, 0, 1) * edge, "smoke": smoke * edge, "fire": wisps, "ring": ring * edge}


class Camera:
    def __init__(self, eye, target, width, height, fov=55):
        forward = target - eye
        self.forward = forward / np.linalg.norm(forward)
        self.right = np.cross(self.forward, [0, 1, 0])
        self.right /= np.linalg.norm(self.right)
        self.up = np.cross(self.right, self.forward)
        self.eye, self.width, self.height = eye, width, height
        self.focal = height / 2 / math.tan(math.radians(fov / 2))

    def project(self, p):
        d = np.asarray(p, float) - self.eye
        z = max(d @ self.forward, 0.1)
        return self.width / 2 + d @ self.right * self.focal / z, self.height / 2 - d @ self.up * self.focal / z, z


def frame_for(direction):
    d = np.array(direction, float)
    d /= np.linalg.norm(d)
    side = np.cross(d, [1, 0, 0] if abs(d[1]) > 0.99 else [0, 1, 0])
    side /= np.linalg.norm(side)
    return d, side, np.cross(side, d)


def spawn_points(emitter):
    center = np.array(emitter.get("at", [0, 0, 0]), float)
    rim = emitter.get("rim")
    if not rim:
        return [(center, emitter.get("aim", [0, 1, 0]))]
    out = []
    for i in range(1, rim["count"] + 1):
        a = i / rim["count"] * 2 * math.pi
        outward = np.array([math.cos(a), 0, math.sin(a)])
        direction = (-outward if rim.get("inward") else outward) + np.array([0, math.tan(math.radians(rim.get("pitch", 0))), 0])
        out.append((center + outward * rim["radius"], direction))
    return out


def simulate(effect):
    """Every particle the effect ever makes: (emitter name, birth, life, position, velocity, rotation, spin)."""
    rng = np.random.default_rng(5)
    particles = []

    def birth(name, t):
        e = effect["emitters"][name]
        return e, t

    for name, e in effect.get("emitters", {}).items():
        births, enabled_at = [], None
        for step in sorted(effect["steps"], key=lambda s: s["at"]):
            if step.get("target") != name:
                continue
            if step["action"] == "emit":
                births += [step["at"]] * step.get("count", 10)
            elif step["action"] == "enable":
                enabled_at = step["at"]
            elif step["action"] == "disable" and enabled_at is not None:
                births += list(np.arange(enabled_at, step["at"], 1 / e.get("rate", 20)))
                enabled_at = None
        if enabled_at is not None:
            births += list(np.arange(enabled_at, effect["duration"], 1 / e.get("rate", 20)))
        for position, direction in spawn_points(e):
            d, side, up = frame_for(direction)
            spread = e.get("spread", [0, 0])
            for t in births:
                a, b = (math.radians(rng.uniform(-s, s)) for s in spread)
                v = d * math.cos(a) * math.cos(b) + side * math.sin(a) * math.cos(b) + up * math.sin(b)
                speed = rng.uniform(*e.get("speed", [0, 0]))
                particles.append((name, t, rng.uniform(*e["lifetime"]), position, v * speed, rng.uniform(*e.get("rotation", [0, 0])), rng.uniform(*e.get("rotSpeed", [0, 0]))))
    return particles


def tween_value(effect, target, prop, t, start=0.0):
    value = start
    for step in sorted(effect["steps"], key=lambda s: s["at"]):
        if step["action"] == "tween" and step.get("target") == target and prop in step["goal"] and t >= step["at"]:
            u = min(1, (t - step["at"]) / max(step.get("time", 0.3), 1e-6))
            u = u * u if step.get("direction") == "In" else 1 - (1 - u) ** 2
            value = value + (step["goal"][prop] - value) * u
    return value


def euler(x, y, z):
    x, y, z = map(math.radians, (x, y, z))
    cx, sx, cy, sy, cz, sz = math.cos(x), math.sin(x), math.cos(y), math.sin(y), math.cos(z), math.sin(z)
    return np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]]) @ np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]]) @ np.array([[cz, -sz, 0], [sz, cz, 0], [0, 0, 1]])


def draw_sprite(image, sprite, corners, color, alpha, additive):
    n = sprite.shape[0]
    box = np.vstack([corners, corners[1] + corners[2] - corners[0]])
    x0, y0 = np.floor(box.min(0)).astype(int)
    x1, y1 = np.ceil(box.max(0)).astype(int) + 1
    x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, image.shape[1]), min(y1, image.shape[0])
    if x1 - x0 < 1 or y1 - y0 < 1:
        return
    source = np.float32([[0, 0], [n, 0], [0, n]])
    matrix = cv2.getAffineTransform(source, np.float32(corners[:3] - [x0, y0]))
    mask = cv2.warpAffine(sprite, matrix, (int(x1 - x0), int(y1 - y0)), flags=cv2.INTER_AREA)[..., None] * alpha
    region = image[y0:y1, x0:x1]
    if additive:
        region += mask * color
    else:
        region[:] = region * (1 - np.clip(mask, 0, 1)) + np.clip(mask, 0, 1) * color


def render(effect, particles, textures, t, width, height, light, eye):
    camera = Camera(np.array(eye, float), np.array(effect.get("lookAt", [0, 2.5, 0]), float), width, height)
    image, floor = backdrop(camera, width, height, light)
    glow = sum(tween_value(effect, n, "Brightness", t) for n in effect.get("lights", {}))
    for box in effect.get("scene", [[-5, 2.5, 0, 2, 5, 1]]):
        x, y, z, w, h, _ = box
        p0, p1 = camera.project([x - w / 2, y + h / 2, z]), camera.project([x + w / 2, y - h / 2, z])
        cv2.rectangle(image, (int(p0[0]), int(p0[1])), (int(p1[0]), int(p1[1])), tuple(min(1, c * 1.5 + 0.03 * glow) for c in floor), -1)
    draw_effect(image, camera, effect, particles, textures, t)
    return develop(image)


def backdrop(camera, width, height, light):
    horizon = camera.project(camera.eye + np.array([camera.forward[0], 0, camera.forward[2]]) * 1000)[1]
    image = np.zeros((height, width, 3), np.float32)
    sky, floor = ((0.62, 0.74, 0.86), (0.42, 0.45, 0.5)) if light else ((0.05, 0.06, 0.1), (0.1, 0.11, 0.14))
    image[: max(0, int(horizon))] = sky
    image[max(0, int(horizon)) :] = floor
    grid = tuple(c * 0.82 for c in floor)
    for k in range(-20, 21, 4):
        for a, b in (((k, 0, -20), (k, 0, 8)), ((-20, 0, k if k < 8 else 8), (20, 0, k if k < 8 else 8))):
            pa, pb = camera.project(a), camera.project(b)
            cv2.line(image, (int(pa[0]), int(pa[1])), (int(pb[0]), int(pb[1])), grid, 1, cv2.LINE_AA)
    return image, floor


def draw_effect(image, camera, effect, particles, textures, t):
    """Adds one effect at time `t`, in the effect's own space, to a float image."""
    draws = []
    for name, start, life, position, velocity, rotation, spin in particles:
        age = t - start
        if not 0 <= age < life:
            continue
        e = effect["emitters"][name]
        drag = e.get("drag", 0) * math.log(2) if e.get("drag") else 0
        travel = (1 - math.exp(-drag * age)) / drag if drag else age
        acceleration = np.array(e.get("acceleration", [0, 0, 0]), float)
        p = position + velocity * travel + 0.5 * acceleration * age * age
        v = velocity * math.exp(-drag * age) + acceleration * age
        draws.append((camera.project(p)[2] - e.get("zOffset", 0), "particle", (e, p, v, age / life, rotation + spin * age, velocity)))
    for kind in ("arcs", "bolts"):
        for name, a in effect.get(kind, {}).items():
            w0, w1 = tween_value(effect, name, "Width0", t), tween_value(effect, name, "Width1", t)
            if max(w0, w1) > 0.01:
                draws.append((camera.project(a.get("at", a.get("finish", [0, 0, 0])))[2] - a.get("zOffset", 0), kind, (name, a, w0, w1)))
    for _, kind, item in sorted(draws, key=lambda d: -d[0]):
        if kind == "particle":
            e, p, v, u, angle, initial = item
            size = sample(e["size"], u)[0]
            alpha = 1 - sample(e["transparency"], u)[0]
            color = sample(color_keys(e), u) / 255 * e.get("brightness", 1)
            squash = e.get("squash", 0)
            wide, tall = size * 2 ** (squash / 2), size * 2 ** (-squash / 2)
            x, y, z = camera.project(p)
            scale = camera.focal / z / 2
            if e.get("velocity") == "Perpendicular":
                _, side, up = frame_for(initial if np.linalg.norm(initial) > 1e-6 else [0, 1, 0])
                corners = np.array([camera.project(p + (sx * side + sy * up) * size / 2)[:2] for sx, sy in ((-1, 1), (1, 1), (-1, -1))])
            else:
                theta = math.radians(angle)
                if e.get("velocity") == "Parallel" and np.linalg.norm(v) > 0.01:
                    q = camera.project(p + v / np.linalg.norm(v) * 0.5)
                    theta = math.atan2(q[0] - x, -(q[1] - y))
                c, s = math.cos(theta), math.sin(theta)
                right, upward = np.array([c, s]) * wide * scale, np.array([s, -c]) * tall * scale
                corners = np.array([[x, y] - right + upward, [x, y] + right + upward, [x, y] - right - upward])
            role = e["texture"] if e["texture"] in textures else "smoke"
            draw_sprite(image, textures[role], corners, color.astype(np.float32), alpha, e.get("emission", 1) > 0.5)
        else:
            name, a, w0, w1 = item
            if kind == "arcs":
                turned = np.zeros(3)
                for step in effect["steps"]:
                    if step["action"] == "turn" and step["target"] == name and t >= step["at"]:
                        u = min(1, (t - step["at"]) / step.get("time", 0.3))
                        turned += np.array(step["degrees"], float) * (1 - (1 - u) ** 2)
                rotation = euler(*a.get("tilt", [0, 0, 0])) @ euler(*turned)
                angles = np.radians(np.linspace(a["from"], a["to"], 40))
                radial = np.stack([np.sin(angles), 0 * angles, -np.cos(angles)], 1) @ rotation.T
                center = np.array(a.get("at", [0, 0, 0]), float)
                middle, across = center + radial * a["radius"], radial
            else:
                u = np.linspace(0, 1, 30)[:, None]
                middle = np.array(a["start"], float) * (1 - u) + np.array(a["finish"], float) * u
                line = middle[-1] - middle[0]
                across = np.cross(line, camera.forward)
                across = np.repeat((across / np.linalg.norm(across))[None], len(middle), 0)
            count = len(middle)
            layer = np.zeros(image.shape, np.float32)
            for i in range(count - 1):
                u = i / (count - 1)
                half = (w0 * (1 - u) + w1 * u) / 2
                color = sample(color_keys(a), u) / 255 * a.get("brightness", 2) * (1 - sample(a["transparency"], u)[0]) * math.exp(-((2 * u - 1) ** 2) * 2.2)
                for band in np.linspace(-0.9, 0.9, 9):
                    lower, upper = (band - 0.1) * half, (band + 0.1) * half
                    quad = np.array([camera.project(middle[i] + across[i] * lower)[:2], camera.project(middle[i] + across[i] * upper)[:2], camera.project(middle[i + 1] + across[i + 1] * upper)[:2], camera.project(middle[i + 1] + across[i + 1] * lower)[:2]])
                    cv2.fillConvexPoly(layer, np.int32(quad), (color * math.exp(-(band**2) * 3)).tolist())
            image += cv2.GaussianBlur(layer, (0, 0), 1.2)


def develop(image):
    """Bloom and tone mapping: float scene to 8-bit RGB."""
    bright = np.clip(image - 0.9, 0, 4)
    image += 0.35 * cv2.GaussianBlur(bright, (0, 0), 7) + 0.2 * cv2.GaussianBlur(bright, (0, 0), 20)
    return (np.clip(1 - np.exp(-1.35 * image), 0, 1) * 255).astype(np.uint8)


def preview(effect, out, frames, light, times, eye):
    textures = {k: v.astype(np.float32) for k, v in make_textures().items()}
    particles = simulate(effect)
    if not times:
        # Sample densely around the first beats, where everything happens.
        times = [effect["duration"] * (i / frames) ** 1.7 for i in range(frames)]
        times[0] = 0.02
    cells = []
    for t in times:
        cell = render(effect, particles, textures, t, 300, 260, light, eye)[..., ::-1].copy()
        cv2.putText(cell, f"{t:.2f}s", (6, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (230, 230, 230), 1, cv2.LINE_AA)
        cells.append(cell)
    while len(cells) % 4:
        cells.append(np.zeros_like(cells[0]))
    cv2.imwrite(out, np.vstack([np.hstack(cells[i : i + 4]) for i in range(0, len(cells), 4)]))
    print(f"wrote {out}: {effect['name']}, {len(times)} frames, {len(particles)} particles in total")


def video(effect, out, light, eye, slow, fps=30):
    """Writes .mp4 or .gif. `slow` 4 plays at quarter speed, the best way to judge timing."""
    textures = {k: v.astype(np.float32) for k, v in make_textures().items()}
    particles = simulate(effect)
    count = int(effect["duration"] * slow * fps)
    save_video(out, (render(effect, particles, textures, i / fps / slow, 480, 400, light, eye) for i in range(count)), fps)
    print(f"wrote {out}: {effect['name']}, {count / fps:.1f} s at {1 / slow:g}x speed")


def play_anywhere(path):
    """OpenCV writes MPEG-4 Part 2, which browsers and phones refuse. Re-encode when ffmpeg is here."""
    if not shutil.which("ffmpeg"):
        print("note: ffmpeg not found; this mp4 may not play in a browser (use a .gif to share)")
        return
    fresh = path + ".h264.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-c:v", "libx264", "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart", fresh], check=True)
    os.replace(fresh, path)


def save_video(out, frames, fps):
    if out.endswith(".gif"):
        from PIL import Image

        images = [Image.fromarray(f).quantize(128) for f in frames]
        images[0].save(out, save_all=True, append_images=images[1:], duration=int(1000 / fps), loop=0)
        return
    writer = None
    for frame in frames:
        if writer is None:
            writer = cv2.VideoWriter(out, cv2.VideoWriter_fourcc(*"mp4v"), fps, (frame.shape[1], frame.shape[0]))
        writer.write(frame[..., ::-1])
    writer.release()
    play_anywhere(out)


def check(effect):
    notes, emitters = [], effect.get("emitters", {})
    known = set(emitters) | set(effect.get("arcs", {})) | set(effect.get("bolts", {})) | set(effect.get("lights", {}))
    used, latest = set(), 0.0
    for step in effect["steps"]:
        target = step.get("target")
        if target:
            used.add(target)
            if target not in known:
                notes.append(f"[fix] step at {step['at']} targets {target}, which does not exist")
        latest = max(latest, step["at"] + step.get("time", 0))
        if step["action"] in ("emit", "disable") and target in emitters:
            latest = max(latest, step["at"] + emitters[target]["lifetime"][1])
    for name in sorted(known - used):
        notes.append(f"[check] {name} is never used by a step")
    if latest > effect["duration"] + 0.01:
        notes.append(f"[fix] duration {effect['duration']} ends before the last particle or tween at {latest:.2f} s")
    particles = simulate(effect)
    peak = max((sum(1 for p in particles if p[1] <= t < p[1] + p[2]) for t in np.arange(0, effect["duration"], 0.05)), default=0)
    if peak > effect.get("budget", 150):
        notes.append(f"[check] {peak} particles alive at peak; budget is {effect.get('budget', 150)}")
    for name, e in emitters.items():
        first, last = e["transparency"][0][1], e["transparency"][-1][1]
        if last < 0.95:
            notes.append(f"[check] {name} pops out: it ends at transparency {last}")
        if first < 0.25 and e["lifetime"][1] > 0.35 and e.get("emission", 1) < 0.5:
            notes.append(f"[check] {name} (smoke) appears at full opacity; ramp it in")
        if e.get("velocity") == "Parallel" and e.get("squash", 0) > 0:
            notes.append(f"[fix] {name} stretches across its travel direction; use a negative squash")
        if e["texture"] not in TEXTURES and not e["texture"].startswith("rbxasset"):
            notes.append(f"[fix] {name} has unknown texture {e['texture']}")
    tweens = {}
    for step in effect["steps"]:
        if step["action"] == "tween":
            for prop, value in step["goal"].items():
                tweens[(step["target"], prop)] = value
    for (target, prop), value in tweens.items():
        if prop in ("Width0", "Width1", "Brightness") and value != 0:
            notes.append(f"[fix] {target}.{prop} is never tweened back to 0")
    spawn = sorted({round(s["at"], 3) for s in effect["steps"]})
    if len(spawn) < 3 and effect["duration"] > 0.5:
        notes.append("[check] everything starts at once; stagger layers by 0.02-0.08 s")
    print(f"{effect['name']}: {'clean' if not notes else ''} (peak {peak} particles)")
    for note in notes:
        print("  " + note)
    return any(n.startswith("[fix]") for n in notes)


def luau(value, key=None):
    if isinstance(value, bool):
        return str(value).lower()
    if isinstance(value, (int, float)):
        return f"{value:g}"
    if isinstance(value, str):
        return json.dumps(value)
    if isinstance(value, list):
        return "{ " + ", ".join(luau(v) for v in value) + " }"
    return "{ " + ", ".join(f"{k} = {luau(v, k)}" for k, v in value.items()) + " }"


def export(out, effects):
    lines = [
        "--!strict",
        "-- Generated by scripts/vfxtool.py from assets/effects/*.json. Edit the JSON, not this file.",
        "-- local template = VfxBuilder.build(Effects.HitSpark)",
        "-- VfxTimeline.play(VfxTimeline.specOf(template, Effects.HitSpark), origin)",
        "",
        "local VfxBuilder = require(script.Parent.VfxBuilder)",
        "",
        "local effects: { [string]: VfxBuilder.Data } = {",
    ]
    for effect in effects:
        lines += [f"\t{effect['name']} = {{", f'\t\tname = "{effect["name"]}",', f"\t\tduration = {effect['duration']:g},"]
        for group in ("emitters", "arcs", "bolts", "lights"):
            if effect.get(group):
                lines.append(f"\t\t{group} = {{")
                for name, item in effect[group].items():
                    item = dict(item)
                    if "texture" in item and item["texture"] in TEXTURES:
                        item["texture"] = f"rbxasset://textures/particles/{TEXTURES[item['texture']]}.dds"
                    if group == "lights":
                        item["color"] = rgb(item["color"])
                    elif "color" in item:
                        item["color"] = color_keys(item)
                    lines.append(f"\t\t\t{name} = {{")
                    lines += [f"\t\t\t\t{k} = {luau(v)}," for k, v in item.items()]
                    lines.append("\t\t\t},")
                lines.append("\t\t},")
        lines.append("\t\tsteps = {")
        for step in sorted(effect["steps"], key=lambda s: s["at"]):
            parts = []
            for k, v in step.items():
                if k == "direction":
                    parts.append(f"direction = Enum.EasingDirection.{v}")
                elif k == "style":
                    parts.append(f"style = Enum.EasingStyle.{v}")
                elif k == "color":
                    parts.append("color = Color3.fromRGB({}, {}, {})".format(*rgb(v)))
                else:
                    parts.append(f"{k} = {luau(v)}")
            lines.append("\t\t\t{ " + ", ".join(parts) + " },")
        lines += ["\t\t},", "\t},"]
    lines += ["}", "", "return table.freeze(effects)", ""]
    with open(out, "w") as handle:
        handle.write("\n".join(lines))
    print(f"wrote {out}: {len(effects)} effects")


def load(path):
    with open(path) as handle:
        return json.load(handle)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    p = commands.add_parser("preview")
    p.add_argument("effect")
    p.add_argument("out")
    p.add_argument("--frames", type=int, default=8)
    p.add_argument("--times", default="")
    p.add_argument("--light", action="store_true", help="daylight background")
    p.add_argument("--eye", default="", help="camera position x,y,z (default: the effect's \"eye\")")
    p = commands.add_parser("video")
    p.add_argument("effect")
    p.add_argument("out")
    p.add_argument("--slow", type=float, default=3)
    p.add_argument("--light", action="store_true")
    p = commands.add_parser("check")
    p.add_argument("effects", nargs="+")
    p = commands.add_parser("export")
    p.add_argument("out")
    p.add_argument("effects", nargs="+")
    args = parser.parse_args()
    if args.command == "preview":
        times = [float(t) for t in args.times.split(",") if t]
        effect = load(args.effect)
        preview(effect, args.out, args.frames, args.light, times, [float(v) for v in args.eye.split(",")] if args.eye else effect.get("eye", [8, 6, 17]))
    elif args.command == "video":
        effect = load(args.effect)
        video(effect, args.out, args.light, effect.get("eye", [8, 6, 17]), args.slow)
    elif args.command == "check":
        sys.exit(1 if any([check(load(e)) for e in args.effects]) else 0)
    else:
        export(args.out, [load(e) for e in args.effects])


if __name__ == "__main__":
    main()
