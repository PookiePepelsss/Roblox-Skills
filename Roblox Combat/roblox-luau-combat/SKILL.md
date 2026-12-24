---
name: roblox-luau-combat
description: Build Roblox combat that feels good and is fair - melee combos, sword and fist movesets, hit detection, blocking, parries, guard break, stun, knockback, hit stop, and input buffering. Each move is one JSON file joining its animation, effects, hitbox, damage, and hit reaction; a tool renders the whole hit as a video without Studio, measures frame data, and finds infinite stunlocks and hitboxes that reach past the weapon. Ships 9 ready sword and unarmed moves and server-authoritative Luau modules with client prediction. Use whenever the user wants a combat system, M1 combo, battlegrounds or anime fighting moves, sword fighting, a new attack or finisher, blocking or parrying, or says combat feels weak, laggy, unfair, spammy, or that hits do not connect. Single clips alone go to roblox-luau-animation, effects alone to roblox-luau-vfx.
---

# Roblox Luau Combat

A hit feels good when the pose, the slash, the hitbox, the pause, and the reaction all happen together, and it is fair when both players can read it and answer it. This skill keeps those in one file per move, shows you the result before Studio, and exports the same numbers to server and client.

Needs the `roblox-luau-animation` and `roblox-luau-vfx` skills beside it (the tool finds them). Code follows `roblox-luau-programming`.

## Workflow

1. **Decide the moveset**: which button starts what, what each move is for (fast poke, combo filler, slow punish, ender). Use `references/design.md`.
2. **Start from the nearest move** in `assets/moves/`. New clip or effect needed? Make it with the animation or VFX skill's tool first.
3. **Look at the hit**: `scripts/movetool.py preview`, and open the image. Check the four contact questions below. Render the whole combo, not only single moves.
4. **Check**: `scripts/movetool.py check` on the whole moveset together. Fix every `[fix]`; read every `[check]` and either fix it or say why it stands. Read the follow-up list: is each combo link what you intended?
5. **Show the user the video** (`movetool.py video`), at normal speed and with `--slow 3`.
6. **Export** `Moves.luau` and wire it (`references/wiring.md`).
7. **Playtest with two clients** and simulated lag (Studio's network settings), then tune numbers in the JSON and export again. Never edit `Moves.luau` by hand.

```
python3 scripts/movetool.py preview assets/moves/SwordSlash1.json out.png assets/moves/SwordSlash2.json --frames 12
python3 scripts/movetool.py video   assets/moves/SwordSlash1.json out.mp4 assets/moves/SwordSlash2.json assets/moves/SpinSlash.json
python3 scripts/movetool.py check   assets/moves/*.json
python3 scripts/movetool.py export  Moves.luau assets/moves/*.json
```

Needs `pip install numpy opencv-python-headless`. Without a shell, edit copies of the shipped moves conservatively and say they have not been viewed.

**Four contact questions**, on the first active frame and the one after:
- Is the weapon (or fist) in front, crossing the victim, not still behind the shoulder or already past?
- Does the slash travel the same way as the weapon?
- Is the spark on the victim, on the side the blow came from?
- Does the victim move away from the blow, and is the red box about as long as the weapon?

## Rules

1. **The server decides.** Clients send a button name and block up or down, nothing else: never a target, a position, damage, or "I hit". The attacker's own client plays the swing at once so it feels instant; damage waits for the server.
2. **One source of numbers.** Timing, boxes, and damage come from `Moves.luau` on both sides. A second table drifts.
3. **Contact is the loudest frame.** Hit stop, spark, shake, sound, and reaction start together. Before it: a readable wind-up. After it: recovery the opponent can punish.
4. **Interrupting an attacker cancels the hit.** Re-check the swing is still current after every wait (`fighter.isCurrent`).
5. **Every combo ends.** Damage scales down through a combo, unbroken stun is capped, and the last hit of a string has to recover fully.
6. **Every strong option has an answer.** Slow or punishable moves may break guard; fast ones may not. Parry beats pressure, waiting beats parry.
7. **Honest boxes.** The box covers the weapon's reach plus the lunge, with a little generosity. Phantom range feels like cheating to the victim.
8. **Respect players:** screen shake goes through `CameraShake` (reduced motion), and flashes stay under three per second.

## Shipped moves

| Sword | Role | Unarmed | Role |
|---|---|---|---|
| `SwordSlash1` (Light) | Two-handed opener, right to left | `PunchJab` (Light) | Fastest opener |
| `SwordSlash2` | Rising return cut | `PunchCross` | Second hit |
| `SpinSlash` | Light ender, launches, hits all around | `Uppercut` | Light ender, launches |
| `SwordSlam` (Heavy) | Slow, big guard damage | `Kick` | Roundhouse after the jab, pushes away |
| | | `SpinKick` | Heavy ender after the cross, launches |

Both sets press `Light` to open, so export each weapon to its own module: `export SwordMoves.luau assets/moves/{Sword*,SpinSlash}.json`, `export FistMoves.luau assets/moves/{Punch*,Uppercut,Kick,SpinKick}.json`. The tool refuses two openers on one button.

## References

| Need | Read |
|---|---|
| Move JSON fields, reading the check output, fixing faults | `references/moves.md` |
| Frame data, combos, balance numbers, block and parry design, what makes hits feel weak | `references/design.md` |
| Server and client wiring, lag, NPCs, abilities, exploits | `references/wiring.md` |

Assets: `Fighter.luau` (rules for one fighter; pure, unit-tested), `CombatServer.luau`, `CombatClient.luau`, `Hitbox.luau`, `Slide.luau` (lunge and knockback), `Moves.luau` (the sword set, generated; never read or edit).
