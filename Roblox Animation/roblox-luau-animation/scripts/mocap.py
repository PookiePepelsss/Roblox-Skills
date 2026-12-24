#!/usr/bin/env python3
"""Turn a motion capture recording (BVH) into an R15 clip for animtool.py.

  python3 mocap.py scan  walk.bvh                    where the hands and feet move fastest
  python3 mocap.py sheet walk.bvh out.png [--from 1 --to 3 --frames 24] [--view side]
  python3 mocap.py build recipes.json clips/ --bvh DIR [--only Kick,Run]

scan and sheet are for finding a moment; build cuts it, retimes it, and writes clip JSON.

Recipe fields ({"clips": [...]}, examples in assets/mocap-recipes.json; seconds, studs, degrees):
  name, trial, cut [from, to]     the file name without .bvh and the part to use
  warp [[recording s, clip s]..]  timing: close clip times play that stretch faster
  speed                           or one factor for the whole cut
  aim [limb, s]                   turn so this limb points straight ahead at that second
  face_at s | ahead_from [a, b]   or so the chest looks, or the travel goes, straight ahead
  loop, blend                     finds the best matching end and cross-fades the seam
  stride                          longer steps (1.3-1.5 suits Roblox's short legs)
  mirror                          swap left and right
  sword "Left"|"Right"            two-handed grip; the hand nearest the blade in the recording
  spin {from, to, degrees, hop}   add a full turn
  airborne, flat                  skip foot planting; drop jump height (physics does it)
  posture [chest, head]           straighten the recording's forward lean
  keys                            hand-keyed pose layer on top (breathing, exaggeration)
  priority, markers, strike       copied to the clip
The clip gets "step" when the actor travels: move the character like that and feet stay planted.
"""
import argparse
import json
import math
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import animtool as anim

FLIP = np.diag([-1.0, 1.0, -1.0])  # BVH faces +Z with left at +X; Roblox faces -Z with right at +X
HIP_HEIGHT = 2.0


class Bvh:
    """World rotation and position of every joint, already in Roblox axes, at `fps`."""

    def __init__(self, path, fps=60):
        names, parents, offsets, channels, stack = [], [], [], [], []
        with open(path) as handle:
            lines = iter(handle)
            for line in lines:
                word = line.split()
                if not word:
                    continue
                if word[0] in ("ROOT", "JOINT"):
                    parents.append(stack[-1] if stack else -1)
                    names.append(word[1])
                    offsets.append([0, 0, 0])
                    channels.append([])
                    pending = len(names) - 1
                elif word[0] == "End":
                    pending = None
                elif word[0] == "{":
                    stack.append(pending)
                elif word[0] == "}":
                    stack.pop()
                elif word[0] == "OFFSET" and stack[-1] is not None:
                    offsets[stack[-1]] = [float(v) for v in word[1:4]]
                elif word[0] == "CHANNELS":
                    channels[stack[-1]] = word[2:]
                elif word[0] == "Frame" and word[1] == "Time:":
                    rate = 1 / float(word[2])
                    break
            motion = np.array([[float(v) for v in line.split()] for line in lines if line.strip()])
        step = max(1, round(rate / fps))
        motion = motion[::step]
        self.fps, self.names, count = rate / step, names, len(motion)
        self.length = count / self.fps
        self.rotation, self.position, column = {}, {}, 0
        for i, name in enumerate(names):
            local, shift = np.repeat(np.eye(3)[None], count, 0), np.repeat(np.array(offsets[i], float)[None], count, 0)
            for channel in channels[i]:
                value = motion[:, column]
                column += 1
                axis = "XYZ".index(channel[0])
                if channel.endswith("position"):
                    shift[:, axis] = value + offsets[i][axis]
                else:
                    local = local @ axis_turn(axis, np.radians(value))
            if parents[i] < 0:
                self.rotation[name], self.position[name] = local, shift
            else:
                up = names[parents[i]]
                self.rotation[name] = self.rotation[up] @ local
                self.position[name] = self.position[up] + np.einsum("nij,nj->ni", self.rotation[up], shift)
        for name in names:
            self.rotation[name] = FLIP @ self.rotation[name] @ FLIP
            self.position[name] = self.position[name] @ FLIP


def axis_turn(axis, angle):
    c, s, m = np.cos(angle), np.sin(angle), np.zeros((len(angle), 3, 3))
    a, b = [(1, 2), (2, 0), (0, 1)][axis]
    m[:, axis, axis], m[:, a, a], m[:, b, b], m[:, a, b], m[:, b, a] = 1, c, c, -s, s
    return m


def unit(v):
    return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)


def smooth(values, radius):
    """Gaussian average over time; keeps the ends in place."""
    if radius <= 0:
        return values
    reach = int(3 * radius) + 1
    kernel = np.exp(-0.5 * (np.arange(-reach, reach + 1) / radius) ** 2)
    kernel /= kernel.sum()
    padded = np.concatenate([np.repeat(values[:1], reach, 0), values, np.repeat(values[-1:], reach, 0)])
    return np.stack([np.convolve(padded[:, k], kernel, "valid") for k in range(values.shape[1])], 1)


def square(m):
    """Nearest rotations to these matrices."""
    u, _, v = np.linalg.svd(m)
    return u @ v


def smooth_turns(m, radius):
    return square(smooth(m.reshape(len(m), 9), radius).reshape(-1, 3, 3))


class Retarget:
    """A stretch of a recording on the R15 rig: body rotations plus foot targets in studs."""

    def __init__(self, bvh, start=0.0, end=None, face=None, feet_apart=0.28, jitter=1.0, posture=(4, 9), stretch=0.015, stride=1.0, aim=None, face_at=None, ahead_from=None):
        """posture: degrees to lift the chest and head (recordings lean forward); stretch: extra
        leg extension, because boxy legs show every degree of knee bend; aim: (limb, seconds)
        turns the clip so that limb points straight ahead at that moment; face_at: a second at
        which the chest should look straight ahead; ahead_from: (from, to) seconds whose travel
        should point straight ahead."""
        a, b = int(start * bvh.fps), int(min(end or bvh.length, bvh.length) * bvh.fps)
        self.fps, self.count = bvh.fps, b - a
        P = {k: v[a:b] for k, v in bvh.position.items()}
        R = {k: v[a:b] for k, v in bvh.rotation.items()}
        ahead = -smooth_turns(R["Spine1"], 3)[:, :, 2]
        if face is None:  # look where the chest looks on average
            mean = ahead.mean(0)
            face = math.degrees(math.atan2(-mean[0], -mean[2]))
        if face_at is not None:
            way = ahead[min(len(ahead) - 1, max(0, int(face_at * bvh.fps) - a))]
            face = math.degrees(math.atan2(-way[0], -way[2]))
        if ahead_from:
            line = P["Hips"][int(ahead_from[1] * bvh.fps) - a - 1] - P["Hips"][int(ahead_from[0] * bvh.fps) - a]
            face = math.degrees(math.atan2(-line[0], -line[2]))
        if aim:
            i = int(aim[1] * bvh.fps) - a
            line = P[aim[0]][i] - P["Hips"][i]
            face = math.degrees(math.atan2(-line[0], -line[2]))
        turn = anim.ry(math.radians(-face))
        self.turn = turn
        P = {k: v @ turn.T for k, v in P.items()}
        R = {k: turn @ v for k, v in R.items()}
        leg = np.linalg.norm(P["LeftUpLeg"] - P["LeftLeg"], axis=1).mean() + np.linalg.norm(P["LeftLeg"] - P["LeftFoot"], axis=1).mean()
        scale = (anim.THIGH + anim.SHIN) / leg
        floor = min(np.percentile(bvh.position[f][:, 1], 3) for f in ("LeftToeBase", "RightToeBase"))
        ankle = min(np.percentile(bvh.position[f][:, 1], 5) for f in ("LeftFoot", "RightFoot"))
        origin = np.array([P["Hips"][0, 0], 0, P["Hips"][0, 2]])

        self.body = {"LowerTorso": smooth_turns(R["Hips"], jitter), "UpperTorso": smooth_turns(R["Spine1"], jitter), "Head": smooth_turns(R["Head"], jitter)}
        for part, lift in zip(("UpperTorso", "Head"), posture):
            self.body[part] = self.body[part] @ anim.rx(math.radians(lift))
        middle = (P["LeftUpLeg"] + P["RightUpLeg"]) / 2
        self.hips = smooth((middle - origin) * scale, jitter)
        self.hips[:, 1] = smooth((middle[:, 1:2] - ankle) * scale + 0.25, jitter)[:, 0] + stretch * (anim.THIGH + anim.SHIN)
        self.hips[:, 2] *= stride  # Roblox legs are short: longer steps keep the feeling of speed
        for side, sign in (("Right", 1), ("Left", -1)):
            shoulder, elbow, wrist = P[side + "Arm"], P[side + "ForeArm"], P[side + "Hand"]
            upper, lower = unit(elbow - shoulder), unit(wrist - elbow)
            bend = np.cross(upper, lower)
            hinge = R[side + "Arm"] @ np.array([0, float(sign), 0])
            # A straight arm has no bend plane, so lean on the recorded shoulder twist there.
            weight = np.clip(np.linalg.norm(bend, axis=1, keepdims=True) * 2.5 - 0.3, 0, 1)
            hinge = unit(smooth(unit(bend) * weight + hinge * (1 - weight), jitter + 1))
            self.body[side + "UpperArm"] = bone(smooth(upper, jitter), hinge)
            self.body[side + "LowerArm"] = bone(smooth(lower, jitter), hinge)
            rest = np.column_stack([[0, sign, 0], [-sign, 0, 0], np.cross([0, sign, 0], [-sign, 0, 0])])
            wrist_turn = rest.T @ np.swapaxes(R[side + "ForeArm"], 1, 2) @ R[side + "Hand"] @ rest
            self.body[side + "Hand"] = self.body[side + "LowerArm"] @ smooth_turns(wrist_turn, jitter + 2)
            foot = (P[side + "Foot"] - origin) * scale
            foot[:, 1] = (P[side + "Foot"][:, 1] - ankle) * scale + 0.252
            foot[:, 0] += feet_apart * sign
            foot[:, 2] *= stride
            self.body[side + "Foot"] = smooth_turns(R[side + "Foot"], jitter)
            self.body[side + "Knee"] = unit(smooth(R[side + "UpLeg"] @ np.array([0, 0, -1.0]), jitter + 1))
            setattr(self, side + "Ankle", smooth(foot, jitter))

    def plant(self, height=0.12, speed=2.2, blend=5):
        """Hold a foot perfectly still while the recording shows it resting on the ground."""
        for side in ("Right", "Left"):
            ankle = getattr(self, side + "Ankle")
            pace = np.linalg.norm(np.gradient(ankle, axis=0)[:, [0, 2]], axis=1) * self.fps
            down = (pace < speed) & (ankle[:, 1] < 0.252 + height)
            fixed, weight = ankle.copy(), np.zeros(len(ankle))
            i = 0
            while i < len(down):
                if not down[i]:
                    i += 1
                    continue
                j = i
                while j < len(down) and down[j]:
                    j += 1
                if j - i >= 5:
                    fixed[i:j, [0, 2]] = np.median(ankle[i:j, [0, 2]], axis=0)
                    lo, hi = max(0, i - blend), min(len(ankle), j + blend)
                    fixed[lo:i, [0, 2]], fixed[j:hi, [0, 2]] = fixed[i, [0, 2]], fixed[j - 1, [0, 2]]
                    ramp = np.ones(hi - lo)
                    ramp[: i - lo] = np.linspace(0, 1, i - lo + 2)[1:-1]
                    ramp[j - lo :] = np.linspace(1, 0, hi - j + 2)[1:-1]
                    weight[lo:hi] = np.maximum(weight[lo:hi], ramp)
                i = j
            w = weight[:, None]
            setattr(self, side + "Ankle", ankle * (1 - w) + fixed * w)

    def ground(self):
        """Lift feet that would dip under the floor."""
        for side in ("Right", "Left"):
            ankle, foot = getattr(self, side + "Ankle"), self.body[side + "Foot"]
            lowest = np.full(len(ankle), np.inf)
            for x in (-0.5, 0.5):
                for z in (-0.5, 0.5):
                    lowest = np.minimum(lowest, ankle[:, 1] + (foot @ np.array([x, -0.252, z]))[:, 1])
            ankle[:, 1] += np.maximum(0, -lowest)

    def poses(self):
        """Per frame: joint -> (rotation from its parent, offset), the shape animtool uses."""
        frames = []
        for i in range(len(self.hips)):
            body = {k: v[i] for k, v in self.body.items()}
            hips = body["LowerTorso"]
            out = {"LowerTorso": (hips, None), "UpperTorso": (hips.T @ body["UpperTorso"], np.zeros(3)), "Head": (body["UpperTorso"].T @ body["Head"], np.zeros(3))}
            joint = self.hips[i].copy()
            # Hips sink a little so both feet reach the ground; past that the back heel lifts.
            sink = 0.12
            for _ in range(6):
                drop = 0
                for side, sign in (("Right", 1), ("Left", -1)):
                    socket = joint + hips @ np.array([0.5 * sign, 0, 0])
                    reach = getattr(self, side + "Ankle")[i] - socket
                    flat = reach[0] ** 2 + reach[2] ** 2
                    longest = ((anim.THIGH + anim.SHIN) * 0.995) ** 2
                    if reach @ reach > longest and flat < longest:
                        drop = max(drop, -reach[1] - math.sqrt(longest - flat))
                drop = min(drop, sink)
                sink -= drop
                joint[1] -= drop
                if drop < 1e-3:
                    break
            for side, sign in (("Right", 1), ("Left", -1)):
                chest = body["UpperTorso"]
                out[side + "UpperArm"] = (chest.T @ body[side + "UpperArm"], np.zeros(3))
                out[side + "LowerArm"] = (body[side + "UpperArm"].T @ body[side + "LowerArm"], np.zeros(3))
                out[side + "Hand"] = (body[side + "LowerArm"].T @ body[side + "Hand"], np.zeros(3))
                socket = joint + hips @ np.array([0.5 * sign, 0, 0])
                upper, lower = leg_bones(socket, getattr(self, side + "Ankle")[i], body[side + "Knee"])
                out[side + "UpperLeg"] = (hips.T @ upper, np.zeros(3))
                out[side + "LowerLeg"] = (upper.T @ lower, np.zeros(3))
                out[side + "Foot"] = (lower.T @ body[side + "Foot"], np.zeros(3))
            out["LowerTorso"] = (hips, joint - np.array([0, 2.0, 0]))
            frames.append(out)
        return frames


def bone(direction, hinge):
    up = -unit(direction)
    side = unit(hinge - up * np.sum(hinge * up, axis=-1, keepdims=True))
    return np.stack([side, up, np.cross(side, up)], axis=-1)


def leg_bones(hip, ankle, knee_way):
    reach = ankle - hip
    distance = min(np.linalg.norm(reach), (anim.THIGH + anim.SHIN) * 0.9995)
    way = reach / max(np.linalg.norm(reach), 1e-6)
    pole = knee_way - way * (knee_way @ way)
    pole /= max(np.linalg.norm(pole), 1e-6)
    c = max(-1, min(1, (anim.THIGH**2 + distance**2 - anim.SHIN**2) / (2 * anim.THIGH * distance)))
    knee = way * anim.THIGH * c + pole * anim.THIGH * math.sqrt(1 - c * c)
    side = np.cross(way, pole)
    frames = []
    for v in (knee, way * distance - knee):
        up = -v / np.linalg.norm(v)
        frames.append(np.column_stack([side, up, np.cross(side, up)]))
    return frames


ARM_UPPER, ARM_LOWER = 0.394 + 0.334, 0.259 + 0.501


def reach_arm(chest, shoulder, side, target, elbow_way):
    """Upper and lower arm rotations that put the wrist at `target`."""
    sign = 1 if side == "Right" else -1
    upper = chest
    for _ in range(12):  # the arm hangs half a stud outside its joint, so the start moves too
        start = shoulder + upper @ np.array([0.5 * sign, 0, 0])
        way = target - start
        distance = min(np.linalg.norm(way), (ARM_UPPER + ARM_LOWER) * 0.995)
        way = way / max(np.linalg.norm(way), 1e-6)
        distance = max(distance, 0.35)
        pole = elbow_way - way * (elbow_way @ way)
        pole /= max(np.linalg.norm(pole), 1e-6)
        c = max(-1, min(1, (ARM_UPPER**2 + distance**2 - ARM_LOWER**2) / (2 * ARM_UPPER * distance)))
        elbow = way * ARM_UPPER * c + pole * ARM_UPPER * math.sqrt(1 - c * c)
        hinge = -np.cross(way, pole)
        upper, lower = bone(elbow[None], hinge[None])[0], bone((way * distance - elbow)[None], hinge[None])[0]
    return upper, lower


def mix(a, b, w):
    """Blend two rotation or position arrays by weight per frame."""
    w = np.asarray(w).reshape(-1, *[1] * (a.ndim - 1))
    out = a * (1 - w) + b * w
    return square(out) if a.ndim == 3 else out


def sample(values, at):
    low = np.clip(np.floor(at).astype(int), 0, len(values) - 2)
    return mix(values[low], values[low + 1], np.clip(at - low, 0, 1))


def hold_sword(poses, blades, clip):
    """Point the right hand along the recorded blade and bring the left hand to the hilt."""
    for i, pose in enumerate(poses):
        clip.frames[i] = pose
        world = clip.world(i / clip.fps)
        forearm = world["RightLowerArm"][0]
        back = -blades[i]
        up = forearm[:, 1] - back * (forearm[:, 1] @ back)
        if np.linalg.norm(up) < 0.2:
            up = forearm[:, 2] - back * (forearm[:, 2] @ back)
        up /= np.linalg.norm(up)
        hand = np.column_stack([np.cross(up, back), up, back])
        tip = world["RightHand"][1][1] - back[1] * 3.4
        if tip < 0.15:  # keep the blade out of the floor
            flat = np.hypot(back[0], back[2])
            rise = math.asin(max(-1, min(1, (world["RightHand"][1][1] - 0.15) / 3.4)))
            back = np.array([back[0] / flat * math.cos(rise), math.sin(rise), back[2] / flat * math.cos(rise)])
            up = forearm[:, 1] - back * (forearm[:, 1] @ back)
            up /= np.linalg.norm(up)
            hand = np.column_stack([np.cross(up, back), up, back])
            blades[i] = -back
        pose["RightHand"] = (forearm.T @ hand, np.zeros(3))
        world = clip.world(i / clip.fps)
        chest, center = world["UpperTorso"]
        grip = world["RightHand"][1] - blades[i] * 0.6 - hand[:, 1] * 0.05
        shoulder = center + chest @ np.array([-1, 0.563, 0])
        elbow_way = world["LeftLowerArm"][1] - (grip + shoulder) / 2 + np.array([-0.4, -0.5, 0])
        wrist = grip
        for _ in range(3):
            upper, lower = reach_arm(chest, shoulder, "Left", wrist, elbow_way)
            wrist = grip + lower[:, 1] * 0.275
        pose["LeftUpperArm"] = (chest.T @ upper, np.zeros(3))
        pose["LeftLowerArm"] = (upper.T @ lower, np.zeros(3))
        pose["LeftHand"] = (np.eye(3), np.zeros(3))


def step_curve(clock, start, end):
    """The same ease-out the combat skill's lunges use."""
    u = np.clip((clock - start) / (end - start), 0, 1)
    return u * (2 - u)


def fit_step(out, clock, advance):
    """When should the game move the character so that resting feet do not slide?"""
    best = (np.inf, 0, clock[-1])
    for start in np.arange(0, clock[-1] - 0.1, 0.04):
        for end in np.arange(start + 0.12, clock[-1] + 0.02, 0.04):
            shift = np.diff(step_curve(clock, start, end)[:, None] * advance, axis=0)
            body = np.abs(np.diff(out["hips"][:, [0, 2]], axis=0) - shift[:, [0, 2]]).sum()
            cost = body + 0.5 * np.ptp(out["hips"][:, 2] - step_curve(clock, start, end) * advance[2])
            if cost < best[0]:
                best = (cost, start, min(end, clock[-1]))
    return float(best[1]), float(best[2])


def best_loop(body, begin, first, last, fps):
    """The end near `last` whose pose and motion match `first` best."""
    names = ["LowerTorso", "UpperTorso", "RightUpperArm", "LeftUpperArm", "RightLowerArm", "LeftLowerArm", "RightFoot", "LeftFoot"]
    a = int((first - begin) * fps)
    feet = [getattr(body, side + "Ankle") - body.hips for side in ("Right", "Left")]

    def distance(i):
        total = 0
        for k in (0, 3):  # two frames, so direction of travel counts too
            total += sum(np.abs(body.body[n][a + k] - body.body[n][i + k]).sum() for n in names)
            total += sum(3 * np.abs(f[a + k] - f[i + k]).sum() for f in feet)
        return total

    window = range(max(a + 12, int((last - begin - 0.3) * fps)), min(body.count - 4, int((last - begin + 0.3) * fps)))
    return begin + min(window, key=distance) / fps


def clear_floor(poses, clip):
    """Raise the whole body while any part of it would be under the ground (rolls, falls)."""
    lift = []
    for i, pose in enumerate(poses):
        clip.frames[i] = pose
        lowest = 0.0
        for name, (turn, place) in clip.world(i / clip.fps).items():
            if name != "HumanoidRootPart":
                half = np.array(clip.rig[name][3]) / 2
                lowest = min(lowest, place[1] - np.abs(turn[1]) @ half)
        lift.append(-lowest)
    if max(lift) > 0.02:
        lift = np.maximum(np.array(lift), smooth(np.array(lift)[:, None], 3)[:, 0])
        for pose, up in zip(poses, lift):
            turn, place = pose["LowerTorso"]
            pose["LowerTorso"] = (turn, place + np.array([0, up, 0]))


def build(recipe, folder):
    """Recipe -> clip dictionary with baked tracks. Recipe fields are listed at the top."""
    trial = recipe["trial"]
    path = next(Path(folder).rglob(f"{trial}.bvh"), None)
    if path is None:
        sys.exit(f"{recipe['name']}: {trial}.bvh is not under {folder}")
    bvh = Bvh(path)
    first, last = recipe["cut"]
    margin = 0.35
    begin = max(1 / bvh.fps, first - margin)
    options = {k: recipe[k] for k in ("feet_apart", "jitter", "posture", "stretch", "face", "stride", "face_at", "ahead_from") if k in recipe}
    if "aim" in recipe:
        options["aim"] = tuple(recipe["aim"])
    body = Retarget(bvh, begin, min(bvh.length, last + margin), **options)
    if not recipe.get("airborne"):
        body.plant()
    if recipe.get("loop") and not recipe.get("warp"):
        last = best_loop(body, begin, first, last, bvh.fps)
    blades = None
    if recipe.get("sword"):
        a = int(begin * bvh.fps)
        top = recipe["sword"]  # the hand nearest the blade
        line = bvh.position[top + "Hand"] - bvh.position[("Left" if top == "Right" else "Right") + "Hand"]
        blades = unit(smooth(unit(line[a : a + body.count] @ body.turn.T), 2))
    tracks = {"hips": body.hips, "right": body.RightAnkle, "left": body.LeftAnkle, **body.body}
    if blades is not None:
        tracks["blade"] = blades
    if recipe.get("mirror"):
        flip = np.diag([-1.0, 1.0, 1.0])
        flipped = {}
        for key, value in tracks.items():
            other = {"right": "left", "left": "right"}.get(key) or (key.replace("Right", "#").replace("Left", "Right").replace("#", "Left"))
            flipped[other] = flip @ value @ flip if value.ndim == 3 else value * [-1, 1, 1]
        tracks = flipped

    # Time: warp is [[recording second, clip second], ...]; a steeper part plays faster.
    warp = recipe.get("warp") or [[first, 0], [last, (last - first) / recipe.get("speed", 1)]]
    fps, length = 60, warp[-1][1]
    count = int(round(length * fps)) + 1
    length = (count - 1) / fps
    clock = np.linspace(0, length, count)
    when = np.interp(clock, [w[1] for w in warp], [w[0] for w in warp])
    if len(warp) > 2:
        reach = np.pad(when, 6, mode="reflect", reflect_type="odd")
        when = smooth(reach[:, None], recipe.get("snap", 1.2))[6:-6, 0]
    at = (when - begin) * bvh.fps
    out = {k: sample(v, at) for k, v in tracks.items()}
    out = {k: unit(v) if k in ("blade", "RightKnee", "LeftKnee") else v for k, v in out.items()}

    advance = out["hips"][-1] - out["hips"][0]
    advance[1] = 0
    if recipe.get("loop"):
        blend = min(int(recipe.get("blend", 0.12) * fps), count // 2)
        before = {k: sample(v, at[0] - (clock[-1] - clock[-1 - blend :]) * bvh.fps * (when[-1] - when[0]) / length) for k, v in tracks.items()}
        ramp = np.linspace(0, 1, blend + 1)
        ramp = ramp * ramp * (3 - 2 * ramp)
        for k in out:
            target = before[k] + advance if k in ("hips", "right", "left") else before[k]
            out[k][-blend - 1 :] = mix(out[k][-blend - 1 :], target, ramp)
    keep = np.array(recipe.get("keep", [0, 0, 0]), float)  # part of the travel left inside the clip
    pace = clock / length
    step = None
    if not recipe.get("loop") and np.linalg.norm(advance) > 0.3:
        step = fit_step(out, clock, advance)
        pace = step_curve(clock, *step)
    drift = pace[:, None] * (advance * (1 - keep))
    start = np.array([out["hips"][0, 0], 0, out["hips"][0, 2]])
    if recipe.get("loop"):
        start = out["hips"].mean(0) - drift.mean(0)
        start[1] = 0
    for k in ("hips", "right", "left"):
        out[k] = out[k] - drift - start

    if recipe.get("spin"):
        s = recipe["spin"]
        u = np.clip((clock - s["from"]) / (s["to"] - s["from"]), 0, 1)
        u = u * u * (3 - 2 * u)
        turns = np.stack([anim.ry(math.radians(s["degrees"] * x)) for x in u])
        for k, v in out.items():
            out[k] = turns @ v if v.ndim == 3 else np.einsum("nij,nj->ni", turns, v)
        hop = s.get("hop", 0) * np.sin(np.pi * np.clip((clock - s["from"]) / (s["to"] - s["from"]), 0, 1))
        for k in ("hips", "right", "left"):
            out[k][:, 1] += hop * (1 if k == "hips" else 1.2)

    if recipe.get("flat"):  # physics does the jumping: keep the legs, drop the height
        rise = np.maximum(0, out["hips"][:, 1:2] - 2.0) * [0, 1, 0]
        for k in ("hips", "right", "left"):
            out[k] = out[k] - rise

    ready = Retarget.__new__(Retarget)
    ready.fps, ready.count = fps, count
    ready.hips, ready.RightAnkle, ready.LeftAnkle = out["hips"], out["right"], out["left"]
    ready.body = {k: v for k, v in out.items() if k not in ("hips", "right", "left", "blade")}
    ready.ground()
    poses = ready.poses()
    clip = Posed(recipe["name"], poses, fps)
    clear_floor(poses, clip)
    if blades is not None:
        hold_sword(poses, out["blade"], clip)
    data = {"name": recipe["name"], "loop": bool(recipe.get("loop")), "priority": recipe.get("priority", "Action"), "length": round(length, 4)}
    if recipe.get("loop") and np.linalg.norm(advance) > 1:
        data["speed"] = round(float(np.linalg.norm(advance)) / length, 1)
        data["locomotion"] = True
        contact = []
        for side in ("right", "left"):  # a foot lands just after it is furthest forward
            front = int(np.argmin(out[side][:-1, 2]))
            contact.append({"t": round((front / fps + 0.03) % length, 3), "name": f"Footstep{side[0].upper()}"})
        data["markers"] = sorted(contact, key=lambda m: m["t"])
    if np.linalg.norm(advance) > 0.3 and not recipe.get("loop"):
        # The game moves the character; planted feet stay put when it moves like this.
        data["step"] = {"from": round(step[0], 2), "to": round(step[1], 2), "distance": round(float(-advance[2]), 2)}
    for flag in ("airborne", "strike", "prop"):
        if flag in recipe:
            data[flag] = recipe[flag]
    if recipe.get("sword"):
        data["prop"] = {"part": "RightHand", "size": [0.16, 0.36, 3.9], "offset": [0, 0, -1.45]}
    if recipe.get("keys"):
        data["keys"] = recipe["keys"]  # hand-keyed layer on top, e.g. breathing
    if recipe.get("markers"):
        data["markers"] = recipe["markers"]
    data["source"] = f"CMU motion capture {trial}, {first:g}-{last:g} s"
    data["tracks"] = {
        name: [[round(row[0], 4)] + [round(math.degrees(v), 1) for v in row[1:4]] + ([round(v, 3) for v in row[4:]] if any(abs(v) > 5e-4 for r in rows for v in r[4:]) else []) for row in rows]
        for name, rows in anim.bake(clip, recipe.get("tolerance", 1.2), fps).items()
    }
    return data


class Posed(anim.Clip):
    """Poses straight from a retarget, for looking at a recording before cutting it."""

    def __init__(self, name, poses, fps):
        super().__init__({"name": name, "length": (len(poses) - 1) / fps, "keys": [{"t": 0, "pose": {}}], "feet": False})
        self.frames, self.fps, self.unreached = poses, fps, 0

    def pose(self, t):
        return self.frames[min(len(self.frames) - 1, int(round(t * self.fps)))]


def sheet(path, out, start, end, frames, view, face, scale=22, columns=12):
    import cv2

    bvh = Bvh(path)
    target = Retarget(bvh, start, end, face)
    target.plant()
    target.ground()
    clip = Posed(Path(path).stem, target.poses(), target.fps)
    cells = []
    for i in range(frames):
        t = clip.length * i / (frames - 1)
        shift = clip.pose(t)["LowerTorso"][1]
        clip_centered(clip, t)
        cell = anim.draw(clip, t, view, (int(6.6 * scale), int(7.4 * scale)), scale)
        cv2.putText(cell, f"{start + t:.2f}", (5, 14), cv2.FONT_HERSHEY_SIMPLEX, 0.42, (210, 210, 210), 1, cv2.LINE_AA)
        cells.append(cell)
    while len(cells) % columns:
        cells.append(np.zeros_like(cells[0]))
    cv2.imwrite(out, np.vstack([np.hstack(cells[i : i + columns]) for i in range(0, len(cells), columns)]))


def clip_centered(clip, t):
    pose = clip.frames[min(len(clip.frames) - 1, int(round(t * clip.fps)))]
    pose["LowerTorso"][1][[0, 2]] = 0


def scan(path):
    bvh = Bvh(path)
    print(f"{Path(path).name}: {bvh.length:.1f} s")
    size = np.percentile(bvh.position["Head"][:, 1], 90) / 5
    hips = bvh.position["Hips"]
    for name in ("RightHand", "LeftHand", "RightFoot", "LeftFoot"):
        pace = np.linalg.norm(np.gradient(bvh.position[name] - (hips if "Hand" in name else 0), axis=0), axis=1) * bvh.fps / size
        peaks = [i for i in range(8, len(pace) - 8) if pace[i] == pace[i - 8 : i + 9].max() and pace[i] > np.percentile(pace, 93)]
        peaks = sorted(sorted(peaks, key=lambda i: -pace[i])[:14])
        print(f"  {name:9} " + "  ".join(f"{i / bvh.fps:.2f}({pace[i]:.0f})" for i in peaks))


def compact(data):
    """One line per track, so recipes' output stays diffable."""
    head = {k: v for k, v in data.items() if k != "tracks"}
    rows = ",\n".join(f'    "{name}": {json.dumps(track, separators=(",", ":"))}' for name, track in data["tracks"].items())
    return json.dumps(head, indent=2)[:-2] + ',\n  "tracks": {\n' + rows + "\n  }\n}\n"


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = p.add_subparsers(dest="command", required=True)
    c = commands.add_parser("scan")
    c.add_argument("bvh")
    c = commands.add_parser("sheet")
    c.add_argument("bvh")
    c.add_argument("out")
    c.add_argument("--from", dest="start", type=float, default=0)
    c.add_argument("--to", type=float)
    c.add_argument("--frames", type=int, default=24)
    c.add_argument("--view", default="front34")
    c.add_argument("--face", type=float)
    c = commands.add_parser("build")
    c.add_argument("recipes")
    c.add_argument("out")
    c.add_argument("--bvh", default=".")
    c.add_argument("--only", help="comma-separated clip names")
    a = p.parse_args()
    if a.command == "scan":
        scan(a.bvh)
    elif a.command == "sheet":
        sheet(a.bvh, a.out, a.start, a.to, a.frames, a.view, a.face)
    else:
        for recipe in json.loads(Path(a.recipes).read_text())["clips"]:
            if a.only and recipe["name"] not in a.only.split(","):
                continue
            data = build(recipe, a.bvh)
            (Path(a.out) / f"{data['name']}.json").write_text(compact(data))
            print(f"{data['name']}: {data['length']:.2f} s" + (f", {data['speed']} studs/s" if "speed" in data else "") + (f", steps {data['step']}" if "step" in data else ""))


if __name__ == "__main__":
    main()
