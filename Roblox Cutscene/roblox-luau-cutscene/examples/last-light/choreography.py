#!/usr/bin/env python3
"""LAST LIGHT: the whole fight as data. Run it to write scene.json, then use scenetool.py."""
import json
from pathlib import Path

hero = dict(clips=[], x=[], y=[[0, 0]], face=[[0, 1]], tilt=[[0, 0]], sword=[[0, "sheath"]])
rival = dict(clips=[], x=[], y=[[0, 0]], face=[[0, -1]], tilt=[[0, 0]])
cam = dict(x=[], y=[], width=[], roll=[[0, 0]])
events, hits, stops, slow = [], [], [], []


def play(actor, t, name, fade=0.1, start=0, rate=1):
    actor["clips"].append([t, name, fade, start, rate])


def move(actor, axis, *keys):
    actor[axis] += [list(k) for k in keys]


def shot(t, x, y, width, ease="inout"):
    for k, v in zip(("x", "y", "width"), (x, y, width)):
        cam[k].append([t, round(v * 0.84, 2) if k == "width" else v, ease])


def do(t, what, **more):
    events.append({"t": t, "do": what, **more})


def hit(t, attacker, victim, limb, hold, spark="HitSpark", shake=0.3, sound="punch", **more):
    hits.append([t, attacker, victim, limb])
    if hold:
        stops.append([t, hold])
    do(t, "hit", name=spark, on=victim, by=attacker, shake=shake, sound=sound, **more)


# ------------------------------------------------------------------ act 1: standoff
move(hero, "x", [0, -10], [6.95, -10]); move(rival, "x", [0, 10], [6.95, 10])
play(hero, 0, "Idle"); play(rival, 0, "Idle")
play(hero, 2.4, "Block", 0.45)
play(rival, 2.7, "Loosen", 0.3); play(rival, 4.3, "KaenStance", 0.2)
play(hero, 4.5, "PowerUp", 0.3); play(rival, 4.7, "PowerUp", 0.3)
play(hero, 6.25, "Block", 0.25); play(rival, 6.25, "KaenStance", 0.25)
shot(0, 0, 9, 32); shot(4.4, 0, 5.4, 19); shot(6.2, 0, 4.8, 16); shot(6.9, 0, 4.6, 15.6)
do(0, "fadeIn", time=1.6); do(0.2, "music", name="wind"); do(0, "mood", name="dusk", time=0)
do(2.5, "dust", on="hero", part="LeftFoot"); do(3.4, "sound", name="knuckles", on="rival")
do(4.55, "aura", on="hero", color="blue", stop=6.25); do(4.75, "aura", on="rival", color="red", stop=6.25)
do(4.6, "rumble", time=1.6, strength=0.16); do(4.6, "sound", name="charge"); do(5.0, "crack", x=-10); do(5.1, "crack", x=10)
do(6.25, "silence", time=0.65); do(6.3, "bars", size=0.13, time=0.4)

# ------------------------------------------------------------------ act 2: fists
play(hero, 6.9, "Dash", 0.05, 0.05); play(rival, 6.9, "Dash", 0.05, 0.05)
play(hero, 7.18, "ClashIn", 0.06); play(rival, 7.18, "ClashIn", 0.06)
play(hero, 7.48, "ClashHold", 0.05); play(rival, 7.48, "ClashHold", 0.05)
move(hero, "x", [7.31, -2.75, "in"], [8.05, -2.65, "linear"]); move(rival, "x", [7.31, 2.75, "in"], [8.05, 2.65, "linear"])
do(6.92, "burst", on="hero", color="blue"); do(6.92, "burst", on="rival", color="red")
stops.append([7.31, 0.2]); slow.append([7.31, 7.75, 0.55])
do(7.31, "clash", x=0, y=3.4, shake=1.0); do(7.31, "impact", time=0.12); do(7.31, "sound", name="boom")
shot(7.31, 0, 4.4, 13, "in"); shot(8.0, 0, 4.4, 11.5)
# the exchange: jab, cross, jab
play(rival, 8.08, "Block", 0.1)
play(hero, 8.1, "PunchJab", 0.08); play(hero, 8.45, "PunchCross", 0.07); play(hero, 8.92, "PunchJab", 0.07)
move(hero, "x", [8.22, -1.5, "out"], [8.5, -1.5], [8.64, -0.6, "out"], [8.92, -0.6], [9.03, 0.3, "out"], [9.3, 0.3])
move(rival, "x", [8.22, 2.2, "out"], [8.36, 2.7, "out"], [8.64, 3.0, "out"], [8.8, 3.8, "out"], [9.04, 3.8], [9.2, 4.6, "out"])
do(8.22, "block", on="rival", part="LeftHand"); do(8.64, "block", on="rival", part="LeftHand", shake=0.25)
stops.append([8.64, 0.05])
play(rival, 9.05, "HitFront", 0.03); hit(9.04, "hero", "rival", "LeftHand", 0.07)
shot(9.0, 1.5, 4.2, 11); 
# rival ducks the big cross, answers with a roundhouse
play(hero, 9.38, "PunchCross", 0.08); move(hero, "x", [9.57, 1.2, "out"], [9.86, 1.2])
play(rival, 9.4, "Duck", 0.08); move(rival, "x", [9.4, 4.6], [9.8, 4.4], [9.92, 4.6])
do(9.57, "whiff", on="hero", part="RightHand")
play(rival, 9.86, "Kick", 0.08)
play(hero, 9.86, "Block", 0.1)
hit(10.12, "rival", "hero", "RightFoot", 0.16, shake=0.7, sound="kick", big=True)
play(hero, 10.12, "GutHit", 0.03); play(hero, 10.42, "SlideBrace", 0.12)
move(rival, "x", [10.12, 4.3, "out"], [10.66, 3.8]); move(hero, "x", [10.12, 1.5], [10.95, -12.5, "out"], [11.3, -12.5])
do(10.3, "skid", on="hero", time=0.6)
shot(10.1, 2, 4.2, 10.5); shot(10.8, -4.5, 4.4, 15, "out")
# rival charges, hero rolls under
play(rival, 10.62, "KaenStance", 0.12); play(rival, 10.95, "Run", 0.1, 0, 1.5)
move(rival, "x", [10.95, 3.8], [11.62, -8.2, "linear"], [11.85, -9.3, "out"])
play(rival, 11.36, "Haymaker", 0.1, 0.12)
play(hero, 11.3, "Block", 0.1); play(hero, 11.44, "Roll", 0.06, 0, 1.25)
move(hero, "x", [11.44, -12.5], [12.02, -4.6, "linear"], [12.2, -4.2, "out"])
do(11.46, "ghosts", on="hero", time=0.55, color="blue"); do(11.7, "whiff", on="rival", part="RightHand", big=True); do(10.97, "dust", on="rival", part="LeftFoot")
shot(11.5, -8, 4.2, 12.5); shot(12.2, -6.5, 4.4, 10.5)
hero["face"] += [[12.0, 1], [12.12, -1]]; rival["face"] += [[12.16, -1], [12.3, 1]]
play(rival, 12.12, "KaenStance", 0.12)
# cross into the launcher
play(hero, 12.12, "PunchCross", 0.08); move(hero, "x", [12.31, -5.2, "out"], [12.55, -5.2])
hit(12.31, "hero", "rival", "RightHand", 0.07); play(rival, 12.32, "HitFront", 0.03); move(rival, "x", [12.31, -8.9], [12.5, -9.4, "out"])
play(hero, 12.5, "Uppercut", 0.08, 0.04); move(hero, "x", [12.79, -6.7, "out"], [13.3, -6.7])
hit(12.79, "hero", "rival", "RightHand", 0.18, shake=0.8, sound="heavy", big=True); do(12.79, "impact", time=0.09)
play(rival, 12.79, "AirHitA", 0.04); move(rival, "x", [12.79, -9.2]); move(rival, "y", [12.79, 0], [13.6, 20, "rise"], [13.95, 21])
do(12.8, "launch", x=-9, color="blue")
shot(12.79, -7, 5, 9.5); shot(13.55, -7, 19, 14, "out")
# air combo: vanish, strike, vanish
play(rival, 13.2, "FallBack", 0.15)
play(hero, 13.32, "LeapUp", 0.06); move(hero, "y", [13.32, 0], [13.5, 7, "in"])
do(13.32, "burst", on="hero", color="blue"); do(13.5, "vanish", on="hero", until=13.86)
air = [(13.95, "AirPunchR", 1, -3.1, 0.4, "AirHitA", "RightHand", 0.08), (14.27, "AirPunchL", -1, 3.1, 0.3, "AirHitB", "LeftHand", 0.08), (14.55, "AirKnee", 1, -1.2, -1.0, "AirHitA", "RightLowerLeg", 0.08), (14.8, "AirKick", -1, 3.2, -0.8, "AirHitB", "RightFoot", 0.09), (15.0, "AirPunchR", 1, -3.1, 0.3, "AirHitA", "RightHand", 0.08)]
rx, ry = -8.6, 21.0
for i, (t, clip, face, dx, dy, reaction, limb, wind) in enumerate(air):
    play(hero, t - wind, clip, 0.02)
    hero["face"] += [[t - wind - 0.03, hero["face"][-1][1]], [t - wind - 0.02, face]]
    move(hero, "x", [t - wind - 0.03, hero["x"][-1][1]], [t - wind - 0.02, rx + dx * 1.35], [t, rx + dx, "in"])
    move(hero, "y", [t - wind - 0.03, hero["y"][-1][1]], [t - wind - 0.02, ry + dy], [t, ry + dy])
    move(rival, "x", [t, rx]); move(rival, "y", [t, ry])
    rx, ry = rx + face * 1.0 + 1.2, ry + 0.5
    move(rival, "x", [t + 0.14, rx, "out"]); move(rival, "y", [t + 0.14, ry, "out"])
    rival["face"] += [[t - 0.01, rival["face"][-1][1]], [t, -face]]
    play(rival, t, reaction, 0.02)
    hit(t, "hero", "rival", limb, 0.055, shake=0.35 + i * 0.05, speed=True)
    do(t - wind - 0.02, "blink", on="hero", color="blue")
    if i < len(air) - 1:
        do(t + 0.09, "vanish", on="hero", until=air[i + 1][0] - air[i + 1][7] - 0.02)
shot(13.95, -8, 23, 11); shot(15.0, -3.5, 25.5, 10)
# the spike
do(15.1, "vanish", on="hero", until=15.2)
hero["face"] += [[15.18, 1], [15.19, 1]]
play(hero, 15.2, "AxeKick", 0.02); move(hero, "x", [15.18, hero["x"][-1][1]], [15.19, rx - 1.9], [15.51, rx - 1.7]); move(hero, "y", [15.18, hero["y"][-1][1]], [15.19, ry + 2.2], [15.51, ry + 2.0])
slow.append([15.22, 15.44, 0.4])
hit(15.51, "hero", "rival", "RightFoot", 0.24, shake=1.0, sound="heavy", big=True); do(15.51, "impact", time=0.12)
move(rival, "x", [15.51, rx]); move(rival, "y", [15.51, ry]); play(rival, 15.51, "AirHitB", 0.02); play(rival, 15.58, "FallBack", 0.08)
move(rival, "y", [15.82, 0, "in"]); move(rival, "x", [15.82, 2, "linear"])
play(rival, 15.8, "Crater", 0.03)
shot(15.5, 0, 26.5, 9.5); shot(15.84, 2, 5, 17, "in"); shot(16.6, 3, 4.6, 14)
do(15.56, "meteor", on="rival", stop=15.82, color="blue"); do(15.82, "crater", x=2, shake=1.3); stops.append([15.82, 0.12]); do(15.82, "sound", name="explosion")
play(hero, 15.8, "LeapUp", 0.2, 0.2, 0.3)
move(hero, "x", [15.8, rx - 1.7], [16.55, 14, "linear"]); move(hero, "y", [15.8, ry + 2], [16.55, 0, "quad"], [16.6, 0])
hero["face"] += [[16.0, 1], [16.2, -1]]
play(hero, 16.53, "Land", 0.05); play(hero, 16.95, "Block", 0.2); do(16.55, "dust", on="hero", part="LeftFoot", big=True)

# ------------------------------------------------------------------ act 3: turnabout
do(16.2, "smoke", x=2, time=2.0); do(17.0, "eyes", on="rival", stop=18.0); do(16.9, "sound", name="growl"); do(16.8, "mood", name="blood", time=1.2)
rival["face"] += [[16.2, rival["face"][-1][1]], [16.21, 1]]
move(rival, "x", [16.4, 2], [18.7, 2]); play(rival, 16.3, "GetUp", 0.25, 0.1, 1.1); play(rival, 17.55, "PowerUp", 0.25)
shot(17.4, 3, 4.4, 9.5); shot(18.0, 3.5, 4.6, 9); shot(18.4, 7, 5, 15, "out")
do(18.0, "eruption", on="rival", shake=0.9); do(18.0, "aura", on="rival", color="red", stop=21.0, big=True); do(18.0, "sound", name="fire"); do(18.0, "impact", time=0.08)
play(hero, 18.05, "SlideBrace", 0.08, 0.2, 0.5); move(hero, "x", [18.05, 14], [18.6, 16, "out"], [19.0, 16])
play(rival, 18.7, "Dash", 0.05, 0.05); move(rival, "x", [18.92, 13.4, "in"], [19.05, 13.4])
do(18.72, "burst", on="rival", color="red"); do(18.72, "ghosts", on="rival", time=0.25, color="red")
play(rival, 18.92, "Barrage", 0.06); play(hero, 18.95, "BarrageHit", 0.04)
hits.append([18.96, "rival", "hero", "RightHand"])
do(18.95, "barrage", on="hero", by="rival", stop=20.5)
move(hero, "x", [20.5, 20, "linear"]); move(rival, "x", [20.5, 17.3, "linear"])
shot(19.0, 14.5, 4.4, 9.5, "out"); shot(20.4, 18, 4.4, 7.5)
play(rival, 20.5, "Haymaker", 0.08, 0.08); play(hero, 20.5, "HitFront", 0.06, 0.05, 0.25)
move(hero, "x", [20.84, 20]); move(rival, "x", [20.7, 16.8], [20.84, 17.3, "in"], [21.3, 17.6])
slow.append([20.62, 20.8, 0.5])
hit(20.84, "rival", "hero", "RightHand", 0.24, shake=1.2, sound="heavy", big=True); do(20.84, "impact", time=0.12)
# through the pillars
play(hero, 20.84, "AirHitA", 0.03); play(hero, 20.95, "FallBack", 0.08)
move(hero, "x", [21.75, 66, "linear"], [22.35, 74, "out"], [22.8, 74]); move(hero, "y", [20.84, 0], [21.1, 2.6, "out"], [21.75, 0.4, "in"], [21.9, 0])
do(20.86, "trail", on="hero", stop=21.75, color="red")
do(21.12, "break", x=32, shake=0.7); do(21.38, "break", x=45, shake=0.8)
play(hero, 21.72, "SlideBrace", 0.1, 0.2, 0.7); do(21.75, "skid", on="hero", time=0.6)
shot(20.84, 18.5, 4.4, 8.5); shot(21.1, 32, 5, 14, "in"); shot(21.75, 61, 5, 16, "linear"); shot(22.2, 60, 10, 25, "out")
# the leap and slam
play(rival, 21.6, "LeapUp", 0.1, 0, 0.5); move(rival, "x", [21.6, 17.6], [22.72, 66, "linear"]); move(rival, "y", [21.6, 0], [22.25, 19, "rise"], [22.72, 0, "in"])
do(21.62, "launch", x=18, color="red"); do(22.2, "aura", on="rival", color="red", stop=22.72, big=True)
play(rival, 22.6, "SlamDown", 0.03)
play(hero, 22.42, "Backflip", 0.08, 0.04, 1.15); move(hero, "x", [22.42, 74], [22.98, 82, "linear"], [23.2, 83, "out"]); move(hero, "y", [22.42, 0], [22.7, 2.2, "rise"], [22.98, 0, "quad"])
do(22.72, "slam", x=68, shake=1.2); stops.append([22.72, 0.1]); do(22.72, "sound", name="explosion")
shot(22.72, 72, 6.5, 17, "in"); shot(23.4, 74.5, 5, 14.5)
play(hero, 23.25, "Block", 0.2); play(rival, 23.3, "KaenStance", 0.25)
# the beam
play(rival, 23.75, "BeamCharge", 0.2); do(23.8, "beamCharge", on="rival", stop=24.85); do(23.8, "sound", name="charge")
play(hero, 23.95, "Iai", 0.3); do(24.0, "mood", name="ember", time=0.8)
shot(24.1, 74.5, 4.8, 14); shot(24.8, 74.5, 4.6, 13.5)
play(rival, 24.85, "BeamFire", 0.06); do(24.88, "beam", on="rival", target="hero", stop=27.1, shake=0.5); do(24.88, "sound", name="beam")
play(hero, 25.02, "Draw", 0.03); hero["sword"].append([25.02, "hand"])
do(25.12, "slash", on="hero", name="Draw", shake=0.8); stops.append([25.12, 0.16]); do(25.12, "impact", time=0.1); do(25.12, "sound", name="draw"); do(25.12, "split", on="hero", stop=27.1)
play(hero, 25.36, "SplitBeam", 0.08)
move(hero, "x", [25.12, 83], [27.1, 85, "linear"])
shot(25.12, 76, 4.8, 14, "out"); shot(26.9, 81, 4.6, 9.5)
do(27.1, "sound", name="steam"); play(hero, 27.12, "SwordDown", 0.12); play(hero, 28.0, "SwordLow", 0.05); play(rival, 27.15, "KaenStance", 0.3)
do(27.2, "steam", on="hero", time=1.4); do(27.2, "mood", name="storm", time=1.4)
shot(28.3, 82, 4.6, 9)

# ------------------------------------------------------------------ act 4: finisher
move(rival, "x", [23.0, 66], [28.6, 66]); play(rival, 28.6, "Block", 0.1)
move(hero, "x", [28.55, 85], [28.86, 70.0, "in"], [28.98, 70.0])
play(hero, 28.55, "Dash", 0.05, 0.05); do(28.55, "burst", on="hero", color="blue"); do(28.56, "ghosts", on="hero", time=0.35, color="blue")
play(hero, 28.8, "SwordSlash1", 0.06); play(hero, 29.28, "SwordSlash2", 0.08); play(hero, 29.72, "SpinSlash", 0.08)
move(rival, "x", [29.04, 65.6], [29.2, 63.6, "out"], [29.46, 63.6], [29.62, 61.8, "out"], [30.12, 61.8]); move(hero, "x", [29.3, 69.9], [29.46, 68.6, "out"], [29.8, 68.6], [30.12, 65.8, "out"], [30.75, 65.6])
hits += [[29.04, "hero", "rival", "sword"], [29.46, "hero", "rival", "sword"], [30.12, "hero", "rival", "sword"]]
do(29.0, "slash", on="hero", name="Left"); do(29.04, "block", on="rival", part="LeftHand", shake=0.35, sound="clang"); stops.append([29.04, 0.05])
do(29.42, "slash", on="hero", name="Right"); do(29.46, "block", on="rival", part="LeftHand", shake=0.4, sound="clang"); stops.append([29.46, 0.05])
play(rival, 30.04, "ForearmParry", 0.05); do(30.04, "slash", on="hero", name="Spin"); do(30.12, "parry", on="rival", part="RightHand", shake=0.9); stops.append([30.12, 0.22]); do(30.12, "impact", time=0.08); do(30.12, "sound", name="clang")
shot(28.9, 70, 4.6, 12, "out"); shot(29.9, 65.5, 4.4, 10); shot(30.5, 64, 4.4, 9)
play(hero, 30.75, "Backflip", 0.08, 0.06, 1.2); move(hero, "x", [31.3, 75.5, "linear"], [31.6, 77, "out"]); move(hero, "y", [30.75, 0], [31.02, 3, "rise"], [31.3, 0, "quad"])
play(rival, 30.75, "LeapUp", 0.1, 0.1, 0.4); move(rival, "x", [30.75, 61.8], [31.35, 53.5, "linear"], [31.6, 52, "out"]); move(rival, "y", [30.75, 0], [31.05, 5, "rise"], [31.35, 0, "quad"])
play(rival, 31.33, "SlideBrace", 0.08, 0.2, 0.9); play(hero, 31.55, "Iai", 0.35); hero["sword"].append([31.7, "sheath"])
play(rival, 32.0, "PowerUp", 0.3)
shot(31.4, 64.5, 6, 20, "out"); shot(33.4, 64.5, 5, 18)
do(31.9, "aura", on="hero", color="blue", stop=33.55, big=True); do(32.05, "aura", on="rival", color="red", stop=33.55, big=True)
do(32.0, "lightning", on="hero", stop=33.5); do(32.0, "rumble", time=1.5, strength=0.3); do(32.0, "sound", name="charge"); do(32.6, "mood", name="void", time=0.8)
# one cut
play(rival, 33.5, "Dash", 0.1, 0.1, 0.8); play(hero, 33.5, "Dash", 0.1, 0.1, 0.8)
move(hero, "x", [33.5, 77], [33.95, 69, "in"], [34.03, 58, "linear"], [34.4, 56.4, "out"]); move(rival, "x", [33.5, 52], [33.95, 60, "in"], [34.03, 71, "linear"], [34.4, 72.6, "out"])
slow.append([33.56, 33.93, 0.28]); do(33.5, "silence", time=3.0); do(33.55, "ghosts", on="hero", time=0.4, color="blue"); do(33.55, "ghosts", on="rival", time=0.4, color="red")
play(hero, 33.93, "PassCut", 0.03); play(rival, 33.93, "KaenPass", 0.03); hero["sword"].append([33.93, "hand"])
do(34.0, "cut", x=64.5, y=3.1); stops.append([34.0, 0.4]); do(34.0, "impact", time=0.35); do(34.0, "sound", name="cut")
play(hero, 34.4, "CutHold", 0.05); play(rival, 34.4, "KaenPassHold", 0.05)
shot(33.95, 64.5, 4.6, 11.5); shot(34.2, 64.5, 4.6, 13.5, "out"); shot(35.5, 64.5, 4.6, 14.5)
# the click
play(hero, 35.5, "Sheathe", 0.1); do(36.62, "sound", name="click"); hero["sword"].append([36.5, "sheath"])
do(36.62, "slashStorm", on="rival", time=0.55, count=34); play(rival, 36.64, "BarrageHit", 0.05); do(36.64, "sound", name="slashes")
do(37.22, "finale", on="rival", shake=1.6); stops.append([37.22, 0.18]); do(37.22, "impact", time=0.14); do(37.22, "sound", name="explosion"); slow.append([37.22, 37.6, 0.5])
play(rival, 37.22, "Collapse", 0.05, 0.05)
shot(36.6, 65.5, 4.6, 14.5); shot(37.2, 66, 5, 14); shot(37.6, 65, 7, 22, "out"); shot(39.4, 63, 6, 20)
do(38.2, "mood", name="dawn", time=2.2); do(38.65, "dust", on="rival", part="UpperTorso", big=True); do(38.6, "sound", name="thud"); do(38.6, "music", name="calm")
play(hero, 38.6, "Idle", 0.5); play(hero, 39.4, "Walk", 0.35, 0, 1.0); move(hero, "x", [39.4, 56.4], [43.0, 41, "linear"])
shot(40.6, 60, 7, 24); shot(43.0, 59, 9.5, 31)
do(40.4, "title", text="LAST LIGHT", time=2.4); do(42.0, "fadeOut", time=1.0)

length = 43.0
for actor in (hero, rival):
    for k in ("clips", "x", "y", "face", "tilt", "sword"):
        if k in actor:
            actor[k].sort(key=lambda v: v[0])
events.sort(key=lambda e: e["t"])
scene = dict(name="LastLight", length=length, clips=["clips", "../../../roblox-luau-animation/assets/clips", "../../../../Roblox Animation/roblox-luau-animation/assets/clips"], time=dict(stops=sorted(stops), slow=sorted(slow)), actors=dict(hero=hero, rival=rival), camera=cam, pillars=[[32, 17], [45, 15]], hits=sorted(hits), events=events)
Path(__file__).with_name("scene.json").write_text(json.dumps(scene, indent=1))
print(f"{len(events)} events, {len(hits)} hits")
