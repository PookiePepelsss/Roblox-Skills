#!/usr/bin/env python3
"""Author, preview, check, and export R15 / R6 clips without Studio.

  python3 animtool.py preview clip.json out.png [--frames 10] [--view side,front34]
  python3 animtool.py video   clip.json out.mp4 [--slow 3] [--view front34]   (.gif also works)
  python3 animtool.py check   clip.json [clip2.json ...]
  python3 animtool.py export  out.luau clip.json [clip2.json ...]
  Add --r6 to any of them to re-pose an R15 clip on an R6 rig.

preview draws a contact sheet of a posed block rig (numpy + opencv).
check prints measured faults: foot slide, feet through the floor, loop seams, joint limits,
speed contrast, balance. export writes baked tracks for KeyframeBuilder.buildTracks.

Clip JSON (angles in degrees, distances in studs):
{ "name": "Idle", "loop": true, "priority": "Idle", "length": 3.0,
  "lag": {"Head": 0.05, "RightLowerArm": 0.04},        seconds a joint trails its keys
  "markers": [{"t": 0.3, "name": "Hit"}],
  "keys": [ {"t": 0, "ease": "spline",
             "pose": {"UpperTorso": [-5, 0, 0], "LowerTorso": [0, 0, 0, 0, -0.2, 0]},
             "feet": {"R": {"x": 0.5, "y": 0, "z": -0.6, "pitch": 0, "yaw": 0}}} ] }

pose: joint -> [rx, ry, rz] or [rx, ry, rz, px, py, pz], in body axes: X right, Y up, Z back.
  +X swings a limb forward; +X on a torso or the head leans it BACK (use -X to lean forward).
  +Y turns left. +Z moves the right arm out, the left arm in, and leans a torso to the left.
feet: world targets relative to the ground under the root (x right, y height, z back, so
  forward is negative). Legs are solved by IK every baked frame, so planted feet stay planted.
  A foot that moves between two ground keys lifts on its own; ease "linear" keeps it down
  (ground contact in a walk or run). A foot never mentioned stays at rest. "feet": false on the clip keys legs by hand instead.
tracks: baked rows per joint, written by mocap.py from motion capture; "pose" keys then layer on top.
"step": how far and when the game should move the character while the clip plays.
Clip flags: "locomotion" (feet meant to travel), "travel"/"airborne" (skip ground checks),
  "spin" (the body turns past 90 degrees), "prop" {"part", "size", "offset"} for a held weapon.
ease (how a key eases toward the next): spline (flows through, default), in, out, inout,
  linear, hold.
"""
import argparse
import bisect
import json
import os
import subprocess
import shutil
import math
import sys

import numpy as np

REST_FOOT = {"R": (0.5, 0.0, 0.0), "L": (-0.5, 0.0, 0.0)}

# part: (parent, joint position in parent space, joint position in part space, size)
R15 = {
    "LowerTorso": ("HumanoidRootPart", (0, -1, 0), (0, -0.2, 0), (2, 0.4, 1)),
    "UpperTorso": ("LowerTorso", (0, 0.2, 0), (0, -0.8, 0), (2, 1.6, 1)),
    "Head": ("UpperTorso", (0, 0.8, 0), (0, -0.6, 0), (1.2, 1.2, 1.2)),
    "RightUpperArm": ("UpperTorso", (1, 0.563, 0), (-0.5, 0.394, 0), (1, 1.169, 1)),
    "RightLowerArm": ("RightUpperArm", (0, -0.334, 0), (0, 0.259, 0), (1, 1.052, 1)),
    "RightHand": ("RightLowerArm", (0, -0.501, 0), (0, 0.125, 0), (1, 0.3, 1)),
    "RightUpperLeg": ("LowerTorso", (0.5, -0.2, 0), (0, 0.421, 0), (1, 1.217, 1)),
    "RightLowerLeg": ("RightUpperLeg", (0, -0.401, 0), (0, 0.379, 0), (1, 1.193, 1)),
    "RightFoot": ("RightLowerLeg", (0, -0.547, 0), (0, 0.102, 0), (1, 0.3, 1)),
}
R6 = {
    "Torso": ("HumanoidRootPart", (0, 0, 0), (0, 0, 0), (2, 2, 1)),
    "Head": ("Torso", (0, 1, 0), (0, -0.5, 0), (1.2, 1.2, 1.2)),
    "Right Arm": ("Torso", (1, 0.5, 0), (-0.5, 0.5, 0), (1, 2, 1)),
    "Right Leg": ("Torso", (1, -1, 0), (0.5, 1, 0), (1, 2, 1)),
}


def mirrored_rig(rig):
    full = dict(rig)
    for name, (parent, a, b, size) in rig.items():
        if name.startswith("Right"):
            flip = lambda v: (-v[0], v[1], v[2])
            full[name.replace("Right", "Left")] = (parent.replace("Right", "Left"), flip(a), flip(b), size)
    return full


RIGS = {"R15": mirrored_rig(R15), "R6": mirrored_rig(R6)}
LEG_JOINTS = [side + part for side in ("Right", "Left") for part in ("UpperLeg", "LowerLeg", "Foot")]
THIGH, SHIN, ANKLE = 0.421 + 0.401, 0.379 + 0.547, 0.102 + 0.15
# Comfortable ranges in degrees; outside them limbs pass through the body or bend backward.
LIMITS = {"LowerArm": (0, -5, 150), "LowerLeg": (0, -150, 5), "Head": (0, -60, 60)}


def rx(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def ry(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rz(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def euler(x, y, z):
    """Same as CFrame.Angles(x, y, z), degrees in."""
    return rx(math.radians(x)) @ ry(math.radians(y)) @ rz(math.radians(z))


def to_euler(m):
    y = math.asin(max(-1, min(1, m[0, 2])))
    if abs(m[0, 2]) < 0.99999:
        return tuple(map(math.degrees, (math.atan2(-m[1, 2], m[2, 2]), y, math.atan2(-m[0, 1], m[0, 0]))))
    return tuple(map(math.degrees, (math.atan2(m[2, 1], m[1, 1]), y, 0.0)))


def angle_between(a, b):
    return math.degrees(math.acos(max(-1, min(1, (np.trace(a.T @ b) - 1) / 2))))


def ease(kind, u):
    if kind == "hold":
        return 0.0
    if kind == "in":
        return u ** 3
    if kind == "out":
        return 1 - (1 - u) ** 3
    if kind == "inout":
        return u * u * (3 - 2 * u)
    return u


class Channel:
    """One animated vector: keyed values with per-key easing, optional lag and looping."""

    def __init__(self, keys, length, loop, lag=0.0):
        self.keys, self.length, self.loop, self.lag = keys, length, loop, lag

    def slope(self, i):
        """Catmull-Rom tangent, flattened at extremes so keyed poses never overshoot."""
        keys, n = self.keys, len(self.keys)
        if self.loop and n > 2:
            before = keys[i - 1] if i > 0 else (keys[n - 2][0] - self.length, keys[n - 2][1])
            after = keys[i + 1] if i < n - 1 else (keys[1][0] + self.length, keys[1][1])
        else:
            if i in (0, n - 1):
                return np.zeros_like(keys[0][1])
            before, after = keys[i - 1], keys[i + 1]
        here = keys[i]
        left = (here[1] - before[1]) / max(here[0] - before[0], 1e-6)
        right = (after[1] - here[1]) / max(after[0] - here[0], 1e-6)
        blend = (after[1] - before[1]) / max(after[0] - before[0], 1e-6)
        limit = 3 * np.minimum(np.abs(left), np.abs(right))
        return np.where(left * right <= 0, 0.0, np.clip(blend, -limit, limit))

    def at(self, t):
        t -= self.lag
        if self.loop:
            t %= self.length
        keys = self.keys
        if self.loop and t < keys[0][0] and len(keys) > 1:
            t += self.length
        if t <= keys[0][0] or len(keys) == 1:
            return keys[0][1]
        if t >= keys[-1][0]:
            return keys[-1][1]
        i = next(k for k in range(len(keys) - 1) if keys[k + 1][0] >= t)
        (t0, a, kind), (t1, b, _) = keys[i], keys[i + 1]
        u, dt = (t - t0) / (t1 - t0), t1 - t0
        if kind == "spline":
            h = (2 * u**3 - 3 * u**2 + 1, u**3 - 2 * u**2 + u, -2 * u**3 + 3 * u**2, u**3 - u**2)
            return h[0] * a + h[1] * dt * self.slope(i) + h[2] * b + h[3] * dt * self.slope(i + 1)
        return a + (b - a) * ease(kind, u)


class Track:
    """Baked rows [t, rx, ry, rz(, px, py, pz)] in degrees and studs, as mocap.py writes them."""

    def __init__(self, rows):
        self.times = [row[0] for row in rows]
        self.turns = [euler(*row[1:4]) for row in rows]
        self.shifts = [np.array(row[4:7] if len(row) > 4 else [0, 0, 0], float) for row in rows]

    def at(self, t):
        i = bisect.bisect_right(self.times, t)
        if i == 0 or i == len(self.times):
            k = 0 if i == 0 else -1
            return self.turns[k], self.shifts[k]
        u = (t - self.times[i - 1]) / (self.times[i] - self.times[i - 1])
        a, b = self.turns[i - 1], self.turns[i]
        return a @ part_turn(a.T @ b, u), self.shifts[i - 1] * (1 - u) + self.shifts[i] * u


def part_turn(m, u):
    """The rotation that goes `u` of the way through m, the way Roblox eases linearly."""
    angle = math.acos(max(-1, min(1, (np.trace(m) - 1) / 2)))
    axis = np.array([m[2, 1] - m[1, 2], m[0, 2] - m[2, 0], m[1, 0] - m[0, 1]])
    norm = np.linalg.norm(axis)
    if norm < 1e-9:
        return np.eye(3)
    x, y, z = axis / norm
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3) + math.sin(angle * u) * k + (1 - math.cos(angle * u)) * k @ k


class Clip:
    def __init__(self, data):
        self.data = data
        self.name, self.length, self.loop = data["name"], float(data["length"]), bool(data.get("loop"))
        self.rig_name = data.get("rig", "R15")
        self.rig = RIGS[self.rig_name]
        self.use_feet = self.rig_name == "R15" and data.get("feet", True) is not False
        self.tracks = {name: Track(rows) for name, rows in data.get("tracks", {}).items()}
        if self.tracks:
            self.use_feet = False
        keys = sorted(data.get("keys", []), key=lambda k: k["t"])
        lag = data.get("lag", {})
        joints = {name for key in keys for name in key.get("pose", {})}
        unknown = joints - set(self.rig)
        if unknown:
            sys.exit(f"{self.name}: unknown {self.rig_name} parts {sorted(unknown)}")
        self.joints = {}
        for name in joints:
            values = [(k["t"], np.array((list(k["pose"][name]) + [0] * 6)[:6], float), k.get("ease", "spline")) for k in keys if name in k.get("pose", {})]
            self.joints[name] = Channel(self.close(values), self.length, self.loop, lag.get(name, 0.0))
        self.feet = {}
        if self.use_feet:
            for side, rest in REST_FOOT.items():
                values = []
                for k in keys:
                    foot = k.get("feet", {}).get(side) if isinstance(k.get("feet"), dict) else None
                    if foot is not None:
                        values.append((k["t"], np.array([foot.get("x", rest[0]), foot.get("y", 0), foot.get("z", 0), foot.get("pitch", 0), foot.get("yaw", 0), foot.get("knee", 0)], float), foot.get("ease", k.get("ease", "spline"))))
                if not values:
                    values = [(0.0, np.array([*rest, 0, 0, 0], float), "linear")]
                self.feet[side] = Channel(self.close(values), self.length, self.loop)

    def close(self, values):
        if self.loop and values[-1][0] < self.length - 1e-6 and len(values) > 1:
            values = values + [(self.length + values[0][0], values[0][1], "spline")]
        return values

    def pose(self, t):
        """joint -> (rotation, offset) at time t, legs solved from foot targets."""
        out = {name: track.at(t) for name, track in self.tracks.items()}
        for name, channel in self.joints.items():
            v = channel.at(t)
            under = out.get(name, (np.eye(3), np.zeros(3)))
            out[name] = (under[0] @ euler(*v[:3]), under[1] + v[3:])
        self.unreached = 0.0
        for side, channel in self.feet.items():
            foot = channel.at(t).copy()
            foot[1] = max(foot[1], self.step_lift(channel, t))
            self.solve_leg(out, "Right" if side == "R" else "Left", foot)
        return out

    def step_lift(self, channel, t):
        """A foot that moves between two ground keys steps over the floor instead of sliding.
        Keys eased "linear" are ground contact in a locomotion cycle and stay down."""
        if channel.loop:
            t %= self.length
        for (t0, a, kind), (t1, b, _) in zip(channel.keys, channel.keys[1:]):
            if t0 <= t <= t1 and kind != "linear" and max(a[1], b[1]) < 0.05:
                distance = math.hypot(b[0] - a[0], b[2] - a[2])
                if distance > 0.12:
                    return min(0.35, 0.3 * distance) * math.sin(math.pi * ease(kind if kind != "spline" else "inout", (t - t0) / (t1 - t0)))
        return 0.0

    def solve_leg(self, out, side, foot):
        rotation, offset = out.get("LowerTorso", (np.eye(3), np.zeros(3)))
        root = np.array([0, 3.0, 0])
        torso = root + np.array([0, -1, 0]) + offset + rotation @ np.array([0, 0.2, 0])
        sign = 1 if side == "Right" else -1
        hip = torso + rotation @ np.array([0.5 * sign, -0.2, 0])
        foot_rotation = ry(math.radians(foot[4])) @ rx(math.radians(foot[3]))
        # Pitch pivots on the toe edge (toe down) or the heel edge (toe up), so neither digs in.
        pivot = np.array([0, -0.15, -0.5 if foot[3] < 0 else 0.5])
        center = foot[:3] + np.array([0, 0.15, 0]) + (ry(math.radians(foot[4])) @ pivot - foot_rotation @ pivot)
        ankle = center + foot_rotation @ np.array([0, 0.102, 0])
        reach = ankle - hip
        distance = np.linalg.norm(reach)
        longest = (THIGH + SHIN) * 0.9995
        if distance > longest:
            self.unreached = max(self.unreached, distance - longest)
            distance = longest
        direction = reach / np.linalg.norm(reach)
        if self.data.get("spin"):  # full turns: the knees follow the hips, not the foot angle
            pole = rotation @ np.array([0, 0, -1.0])
        else:
            pole = ry(math.radians(foot[4] * 0.6 + foot[5] * -sign)) @ np.array([0, 0, -1.0])
        pole = pole - direction * (pole @ direction)
        pole /= np.linalg.norm(pole)
        cos_hip = max(-1, min(1, (THIGH**2 + distance**2 - SHIN**2) / (2 * THIGH * distance)))
        knee = hip + direction * THIGH * cos_hip + pole * THIGH * math.sqrt(1 - cos_hip**2)
        end = hip + direction * distance
        side_axis = np.cross(direction, pole)

        def bone(a, b):
            up = (a - b) / np.linalg.norm(a - b)
            back = np.cross(side_axis, up)
            return np.column_stack([side_axis, up, back])

        upper, lower = bone(hip, knee), bone(knee, end)
        zero = np.zeros(3)
        out[side + "UpperLeg"] = (rotation.T @ upper, zero)
        out[side + "LowerLeg"] = (upper.T @ lower, zero)
        out[side + "Foot"] = (lower.T @ foot_rotation, zero)

    def world(self, t):
        pose = self.pose(t)
        placed = {"HumanoidRootPart": (np.eye(3), np.array([0, 3.0, 0]))}

        def place(name):
            if name in placed:
                return placed[name]
            parent, a, b, _ = self.rig[name]
            pr, pp = place(parent)
            r, offset = pose.get(name, (np.eye(3), np.zeros(3)))
            rotation = pr @ r
            placed[name] = (rotation, pp + pr @ (np.array(a, float) + offset) - rotation @ np.array(b, float))
            return placed[name]

        for name in self.rig:
            place(name)
        return placed


class R6Clip:
    """An R15 clip re-posed on an R6 rig: straight limbs follow the line from joint to hand or
    foot, the torso takes the chest's rotation, and the body rises or drops so the lowest foot
    stays as high above the ground as it was."""

    def __init__(self, source):
        self.source, self.data = source, source.data
        self.name, self.length, self.loop = source.name, source.length, source.loop
        self.rig_name, self.rig, self.unreached = "R6", RIGS["R6"], 0.0

    def pose(self, t):
        world = self.source.world(t)
        chest, hips = world["UpperTorso"], world["LowerTorso"]
        torso = chest[0]
        out = {"Head": (torso.T @ world["Head"][0], np.zeros(3))}
        for side in ("Right", "Left"):
            for limb, start, a, end in ((" Arm", chest, self.source.rig[side + "UpperArm"][1], side + "Hand"), (" Leg", hips, self.source.rig[side + "UpperLeg"][1], side + "Foot")):
                line = world[end][1] - (start[1] + start[0] @ np.array(a, float))
                down = torso.T @ (line / np.linalg.norm(line))
                turn = np.cross([0, -1, 0], down)
                sine, cosine = np.linalg.norm(turn), -down[1]
                if sine < 1e-6:
                    rotation = np.eye(3) if cosine > 0 else rx(math.pi)
                else:
                    k = turn / sine
                    k = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
                    rotation = np.eye(3) + sine * k + (1 - cosine) * k @ k
                out[side + limb] = (rotation, np.zeros(3))

        def lowest(rotation, position, size):
            half = np.array(size) / 2
            return min((position + rotation @ (half * np.array([a, -1, b])))[1] for a in (-1, 1) for b in (-1, 1))

        wanted = min(lowest(*world[f], self.source.rig[f][3]) for f in ("RightFoot", "LeftFoot"))
        shift = hips[1] - np.array([0, 2.2, 0])
        lift = -math.inf
        for side in ("Right", "Left"):
            _, a, b, size = self.rig[side + " Leg"]
            rotation = torso @ out[side + " Leg"][0]
            position = np.array([0, 3.0, 0]) + torso @ np.array(a, float) - rotation @ np.array(b, float)
            lift = max(lift, wanted - lowest(rotation, position, size))
        for name in ("Head", "Right Arm", "Left Arm", "Right Leg", "Left Leg"):  # rolls and falls
            _, a, b, size = self.rig[name]
            rotation = torso @ out[name][0]
            position = np.array([0, 3.0 + lift, 0]) + torso @ np.array(a, float) - rotation @ np.array(b, float)
            lift += max(0, -0.02 - lowest(rotation, position, size))
        out["Torso"] = (torso, np.array([shift[0], lift, shift[2]]))
        return out

    world = None


# ---------------------------------------------------------------- preview

VIEWS = {"side": (90, 8), "front34": (215, 12), "front": (180, 8), "back": (0, 14), "back34": (30, 22)}
COLORS = {"Right": (80, 140, 245), "Left": (235, 160, 90), "Head": (150, 215, 245), "": (190, 190, 200)}


def clip_parts(clip, world):
    """(name, rotation, position, size) of every rig part, plus the held prop."""
    parts = [(n, *world[n], clip.rig[n][3]) for n in clip.rig]
    prop = clip.data.get("prop")
    if prop:
        part = prop["part"] if prop["part"] in world else "Right Arm"
        r, p = world[part]
        r2 = r @ euler(*prop.get("rotation", [0, 0, 0]))
        parts.append(("prop", r2, p + r @ np.array([0, -clip.rig[part][3][1] / 2, 0]) + r2 @ np.array(prop.get("offset", [0, 0, -2])), prop["size"]))
    return parts


def draw(clip, t, view, size, scale):
    import cv2

    yaw, pitch = VIEWS[view]
    camera = rx(math.radians(pitch)) @ ry(math.radians(-yaw))
    image = np.full((size[1], size[0], 3), 34, np.uint8)
    ground = size[1] - int(0.16 * size[1])

    def project(p):
        q = camera @ (np.asarray(p) - np.array([0, 0, 0]))
        return size[0] / 2 + q[0] * scale, ground - q[1] * scale, q[2]

    for k in range(-4, 5):
        for a, b in (((k, 0, -4), (k, 0, 4)), ((-4, 0, k), (4, 0, k))):
            pa, pb = project(a), project(b)
            cv2.line(image, (int(pa[0]), int(pa[1])), (int(pb[0]), int(pb[1])), (58, 58, 62), 1, cv2.LINE_AA)
    faces = []
    world = clip.world(t)
    parts = clip_parts(clip, world)
    for name, r, p, dims in parts:
        shrink = 0.86 if name != "prop" else 1.0
        h = np.array(dims) / 2 * np.array([shrink, 1, shrink])
        base = (225, 225, 235) if name == "prop" else COLORS["Right" if name.startswith("Right") else "Left" if name.startswith("Left") else "Head" if name == "Head" else ""]
        for axis in range(3):
            for sign in (-1, 1):
                normal = np.zeros(3)
                normal[axis] = sign
                n = camera @ r @ normal
                if n[2] <= 0:
                    continue
                u, v = [i for i in range(3) if i != axis]
                corners = []
                for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    c = normal * h
                    c[u], c[v] = su * h[u], sv * h[v]
                    corners.append(project(p + r @ c))
                light = 0.45 + 0.55 * max(0, n @ np.array([-0.3, 0.75, 0.6]))
                face = name in ("Head",) and axis == 2 and sign == -1
                faces.append((np.mean([c[2] for c in corners]), [(c[0], c[1]) for c in corners], [min(255, x * light * (1.25 if face else 1)) for x in base], face))
    for _, polygon, color, face in sorted(faces, key=lambda f: f[0]):
        points = (np.array(polygon) * 16).astype(np.int32)
        cv2.fillConvexPoly(image, points, color, cv2.LINE_AA, 4)
        cv2.polylines(image, [points], True, [c * 0.55 for c in color], 1, cv2.LINE_AA, 4)
        if face:  # eyes show which way the character looks
            a, b, c, d = [np.array(q) for q in polygon]
            for u in (0.32, 0.68):
                eye = (a * (1 - u) + b * u) * 0.42 + (d * (1 - u) + c * u) * 0.58
                cv2.circle(image, (int(eye[0]), int(eye[1])), 2, (30, 30, 30), -1, cv2.LINE_AA)
    return image


def play_anywhere(path):
    """OpenCV writes MPEG-4 Part 2, which browsers and phones refuse. Re-encode when ffmpeg is here."""
    if not shutil.which("ffmpeg"):
        print("note: ffmpeg not found; this mp4 may not play in a browser (use a .gif to share)")
        return
    fresh = path + ".h264.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-c:v", "libx264", "-crf", "18", "-pix_fmt", "yuv420p", "-movflags", "+faststart", fresh], check=True)
    os.replace(fresh, path)


def video(clip, out, view, slow, scale, fps=30):
    """Writes .mp4 or .gif; loops play three times. `slow` 3 plays at a third of the speed."""
    import cv2

    length = clip.length * (3 if clip.loop else 1) + (0 if clip.loop else 0.3)
    count = int(length * slow * fps)
    times = [i / fps / slow for i in range(count)]
    frames = (draw(clip, t % clip.length if clip.loop else min(t, clip.length), view, (int(8 * scale) // 2 * 2, int(8 * scale) // 2 * 2), scale) for t in times)
    if out.endswith(".gif"):
        from PIL import Image

        images = [Image.fromarray(f[..., ::-1]).quantize(64) for f in frames]
        images[0].save(out, save_all=True, append_images=images[1:], duration=int(1000 / fps), loop=0)
    else:
        writer = None
        for frame in frames:
            if writer is None:
                writer = cv2.VideoWriter(out, cv2.VideoWriter_fourcc(*"mp4v"), fps, (frame.shape[1], frame.shape[0]))
            writer.write(frame)
        writer.release()
        play_anywhere(out)
    print(f"wrote {out}: {clip.name}, {count / fps:.1f} s at {1 / slow:g}x speed")


def preview(clip, out, frames, views, scale):
    import cv2

    times = [clip.length * i / (frames if clip.loop else frames - 1) for i in range(frames)]
    rows = []
    for view in views:
        cells = []
        for t in times:
            cell = draw(clip, t, view, (int(7.4 * scale), int(7.8 * scale)), scale)
            cv2.putText(cell, f"{t:.2f}s", (6, 16), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (200, 200, 200), 1, cv2.LINE_AA)
            for marker in clip.data.get("markers", []):
                if abs(marker["t"] - t) <= clip.length / frames / 2:
                    cv2.putText(cell, marker["name"], (6, 34), cv2.FONT_HERSHEY_SIMPLEX, 0.45, (90, 220, 255), 1, cv2.LINE_AA)
            cells.append(cell)
        rows.append(np.hstack(cells))
    cv2.imwrite(out, np.vstack(rows))
    print(f"wrote {out}: {clip.name}, {frames} frames, views {', '.join(views)}")


# ---------------------------------------------------------------- checks


def travelled(clip, t):
    """Where the game has moved the character by now, for clips that declare a step."""
    step = clip.data.get("step")
    if not step:
        return np.zeros(3)
    u = max(0, min(1, (t - step["from"]) / (step["to"] - step["from"])))
    return np.array([0, 0, -step["distance"] * u * (2 - u)])


def check(clip):
    fps, notes = 60, []
    steps = max(2, int(round(clip.length * fps)))
    times = [clip.length * i / steps for i in range(steps + 1)]
    count = len(times)
    worlds = [clip.world(t) for t in times]
    reach = 0.0
    for t in times:
        clip.pose(t)
        reach = max(reach, clip.unreached)
    if reach > 0.03 and not clip.data.get("airborne"):  # in the air a leg just straightens
        notes.append(f"[fix] reach: a leg is {reach:.2f} studs too short for its foot target; lower the hips or shorten the step")

    foot_names = ("RightFoot", "LeftFoot") if clip.rig_name == "R15" else ("Right Leg", "Left Leg")
    lowest = 0.0
    for name in foot_names:
        half = np.array(clip.rig[name][3]) / 2
        soles = []
        for w in worlds:
            r, p = w[name]
            corners = [p + r @ np.array([sx * half[0], -half[1], sz * half[2]]) for sx in (-1, 1) for sz in (-1, 1)]
            soles.append((min(c[1] for c in corners), p + travelled(clip, times[len(soles)])))
        lowest = min(lowest, min(s[0] for s in soles))
        if not clip.data.get("travel"):
            slide = 0.0
            for (h0, a), (h1, b) in zip(soles, soles[1:]):
                if h0 < 0.03 and h1 < 0.03:
                    slide += np.linalg.norm((b - a)[[0, 2]])
            if slide > 0.3 and not clip.data.get("locomotion"):
                notes.append(f"[check] slide: {name} slides {slide:.2f} studs while touching the ground")
    if lowest < -0.06:
        notes.append(f"[fix] floor: a foot goes {-lowest:.2f} studs through the ground")

    if clip.loop:
        for name in clip.rig:
            gap = angle_between(worlds[0][name][0], worlds[-1][name][0])
            if gap > 1:
                notes.append(f"[fix] seam: {name} jumps {gap:.1f} degrees at the loop point")

    poses = [clip.pose(t) for t in times]
    for name in clip.rig:
        for suffix, (axis, low, high) in LIMITS.items():
            if name.endswith(suffix):
                bends = [to_euler(p[name][0])[axis] for p in poses if name in p]
                if bends and (min(bends) < low - 1 or max(bends) > high + 1):
                    notes.append(f"[check] limit: {name} bends {min(bends):.0f} to {max(bends):.0f} degrees; comfortable is {low} to {high}")

    tip = "RightHand" if clip.rig_name == "R15" else "Right Arm"
    path = np.array([w[tip][1] for w in worlds])
    speed = np.linalg.norm(np.diff(path, axis=0), axis=1) * fps
    if str(clip.data.get("priority", "")).startswith("Action") and clip.data.get("markers"):
        hit = min(len(speed) - 1, int(clip.data["markers"][0]["t"] * fps))
        peak = int(np.argmax(speed))
        average = float(np.mean(speed))
        notes.append(f"[info] timing: {tip} peaks at {speed[peak]:.0f} studs/s at {times[peak]:.2f} s ({speed[peak] / max(average, 0.01):.1f}x average); marker at {times[hit]:.2f} s")
        if speed[peak] < 3 * average:
            notes.append("[check] contrast: the strike is under 3x the clip's average speed; shorten it or lengthen the wind-up")

    if clip.rig_name == "R15" and not clip.data.get("airborne"):
        off = 0
        for w in worlds:
            volumes = {n: float(np.prod(clip.rig[n][3])) for n in clip.rig}
            com = sum(w[n][1] * v for n, v in volumes.items()) / sum(volumes.values())
            xs, zs = [w[f][1][0] for f in foot_names], [w[f][1][2] for f in foot_names]
            if not (min(xs) - 0.6 < com[0] < max(xs) + 0.6 and min(zs) - 0.7 < com[2] < max(zs) + 0.7):
                off += 1
        if off / count > 0.35 and not clip.data.get("locomotion"):
            notes.append(f"[check] balance: weight is outside the feet for {100 * off / count:.0f}% of the clip")
    print(f"{clip.name}: " + ("clean" if not any(n[:6] in ("[fix] ", "[check") for n in notes) else "") )
    for note in notes:
        print("  " + note)
    return any(n.startswith("[fix]") for n in notes)


# ---------------------------------------------------------------- export


def bake(clip, tolerance=0.8, fps=30):
    """joint -> [(t, rx, ry, rz, px, py, pz)] radians, with keys a straight line can replace removed."""
    count = max(1, int(round(clip.length * fps)))
    times = sorted({round(clip.length * i / count, 4) for i in range(count + 1)} | {round(k["t"], 4) for k in clip.data.get("keys", [])} | {round(row[0], 4) for rows in clip.data.get("tracks", {}).values() for row in rows})
    if clip.loop:
        samples = [clip.pose(t if t < clip.length else 0.0) for t in times]
    else:
        samples = [clip.pose(t) for t in times]
    tracks = {}
    for name in sorted(samples[0]):
        rows = [(s[name][0], np.asarray(s[name][1], float)) for s in samples]
        keep = {0, len(times) - 1}

        def split(a, b):
            worst, index = 0.0, None
            va = rows[a][0].T @ rows[b][0]
            angle = math.radians(angle_between(rows[a][0], rows[b][0]))
            axis = np.array([va[2, 1] - va[1, 2], va[0, 2] - va[2, 0], va[1, 0] - va[0, 1]])
            norm = np.linalg.norm(axis)
            axis = axis / norm if norm > 1e-9 else np.array([1.0, 0, 0])
            k = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
            for i in range(a + 1, b):
                u = (times[i] - times[a]) / (times[b] - times[a])
                step = np.eye(3) + math.sin(angle * u) * k + (1 - math.cos(angle * u)) * k @ k
                error = angle_between(rows[a][0] @ step, rows[i][0]) + 30 * np.linalg.norm(rows[a][1] * (1 - u) + rows[b][1] * u - rows[i][1])
                if error > worst:
                    worst, index = error, i
            if index is not None and worst > tolerance:
                keep.add(index)
                split(a, index)
                split(index, b)

        split(0, len(times) - 1)
        track = []
        for i in sorted(keep):
            angles = [math.radians(a) for a in to_euler(rows[i][0])]
            track.append((times[i], *angles, *rows[i][1]))
        if any(abs(v) > 1e-3 for row in track for v in row[1:]):
            tracks[name] = track
    return tracks


def number(v):
    text = f"{v:.3f}".rstrip("0").rstrip(".")
    return "0" if text in ("-0", "") else text


def export(out, clips):
    lines = [
        "--!strict",
        "-- Generated by scripts/animtool.py from assets/clips/*.json. Edit the JSON, not this file.",
        "-- Build one with KeyframeBuilder.buildTracks(Clips.Walk). Each row is",
        "-- { time, rx, ry, rz } or { time, rx, ry, rz, px, py, pz }: radians and studs, body axes.",
        "",
        "local KeyframeBuilder = require(script.Parent.KeyframeBuilder)",
        "",
        "local clips: { [string]: KeyframeBuilder.TrackClip } = {",
    ]
    for clip in clips:
        d = clip.data
        lines.append(f"\t{clip.name} = {{")
        lines.append(f'\t\tname = "{clip.name}",')
        lines.append(f"\t\tlength = {number(clip.length)},")
        lines.append(f"\t\tloop = {str(clip.loop).lower()},")
        lines.append(f"\t\tpriority = Enum.AnimationPriority.{d.get('priority', 'Action')},")
        lines.append(f'\t\trig = "{clip.rig_name}",')
        if d.get("speed"):
            lines.append(f"\t\tauthoredSpeed = {number(d['speed'])},")
        markers = ", ".join(f'{{ time = {number(m["t"])}, name = "{m["name"]}" }}' for m in d.get("markers", []))
        lines.append(f"\t\tmarkers = {{ {markers} }}," if markers else "\t\tmarkers = {},")
        lines.append("\t\ttracks = {")
        for name, track in bake(clip).items():
            moves = any(abs(v) > 5e-4 for row in track for v in row[4:])
            rows = ", ".join("{ " + ", ".join(number(v) for v in (row if moves else row[:4])) + " }" for row in track)
            key = name if " " not in name else f'["{name}"]'
            lines.append(f"\t\t\t{key} = {{ {rows} }},")
        lines += ["\t\t},", "\t},"]
    lines += ["}", "", "return table.freeze(clips)", ""]
    with open(out, "w") as handle:
        handle.write("\n".join(lines))
    print(f"wrote {out}: {len(clips)} clips")


R6Clip.world = Clip.world


def load(path, r6=False):
    with open(path) as handle:
        clip = Clip(json.load(handle))
    return R6Clip(clip) if r6 and clip.rig_name == "R15" else clip


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    p = commands.add_parser("preview")
    p.add_argument("clip")
    p.add_argument("out")
    p.add_argument("--frames", type=int, default=10)
    p.add_argument("--view", default="side,front34")
    p.add_argument("--scale", type=float, default=26)
    p = commands.add_parser("video")
    p.add_argument("clip")
    p.add_argument("out")
    p.add_argument("--slow", type=float, default=1)
    p.add_argument("--view", default="front34")
    p.add_argument("--scale", type=float, default=48)
    p = commands.add_parser("check")
    p.add_argument("clips", nargs="+")
    p = commands.add_parser("export")
    p.add_argument("out")
    p.add_argument("clips", nargs="+")
    for command in commands.choices.values():
        command.add_argument("--r6", action="store_true", help="re-pose R15 clips on an R6 rig")
    args = parser.parse_args()
    if args.command == "preview":
        preview(load(args.clip, args.r6), args.out, args.frames, args.view.split(","), args.scale)
    elif args.command == "video":
        video(load(args.clip, args.r6), args.out, args.view, args.slow, args.scale)
    elif args.command == "check":
        sys.exit(1 if any([check(load(c, args.r6)) for c in args.clips]) else 0)
    else:
        export(args.out, [load(c, args.r6) for c in args.clips])


if __name__ == "__main__":
    main()
