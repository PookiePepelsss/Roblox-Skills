# Recipes

## Start from the clip library

`assets/Clips.luau` (R15) and `assets/ClipsR6.luau` hold 30 baked clips, each reviewed frame by frame in the preview tool. They are large data files: copy them into the project, do not read them. The editable sources are `assets/clips/<Name>.json`.

| Clip | Notes |
|---|---|
| `Idle`, `SwordIdle` | Breathing loops with trailing arms |
| `Walk`, `Run` | Planted feet; `authoredSpeed` drives `AnimationPlayer.matchSpeed` |
| `Jump`, `Fall`, `Land`, `Dash`, `Roll` | Movement states; `Roll` is a full dodge roll |
| `SwordSlash1`, `SwordSlash2`, `SwordSlam` | Two-handed sword combo; marker `Hit` |
| `PunchJab`, `PunchCross`, `Block` | Unarmed, shared guard pose; marker `Hit` |
| `Kick` (roundhouse), `Uppercut`, `SpinKick`, `SpinSlash` | Enders; marker `Hit` |
| `Parry`, `GuardBreak` | Defense: a quick deflect, and the stagger when a guard breaks |
| `CastSpell` | Markers `Charge`, `Release` |
| `HitFront`, `HitBack`, `HitLaunch`, `GetUp`, `Death` | Reactions; `HitLaunch` ends lying down and `GetUp` starts there; `Death` has marker `BodyFall` |
| `Wave`, `Cheer`, `Dance` | Emotes |

Clips whose JSON has a `step` expect the game to move the character that far while they play (`Dash`, `Roll`, `Kick`, `SpinKick`, `CastSpell`); without it the feet skate.

```lua
--!strict
-- Studio: turn a library clip into a KeyframeSequence, preview it, then publish it.
local ServerStorage = game:GetService("ServerStorage")
local AnimationTools = ServerStorage.AnimationTools
local Clips = require(AnimationTools.Clips)
local KeyframeBuilder = require(AnimationTools.KeyframeBuilder)

local sequence = KeyframeBuilder.buildTracks(Clips.SwordSlash1)
sequence.Parent = ServerStorage -- save from here with the Animation Clip Editor
local animation = KeyframeBuilder.preview(sequence) -- Studio-only temporary id

return animation
```

## New clip from JSON

Copy the nearest file in `assets/clips/`, change it, and look at it:

```
python3 scripts/animtool.py preview my.json out.png --view side,front34 --frames 10
python3 scripts/animtool.py video my.json out.mp4 --slow 2     # or .gif
python3 scripts/animtool.py check my.json
python3 scripts/animtool.py export MyClips.luau my.json        # add --r6 for an R6 rig
```

What makes the library clips work, worth copying into every new clip:

- **Wind-up, strike, hold.** `SwordSlash1` coils for 0.22 s (`inout`, then a 0.04 s stretch), strikes in 0.07 s (`in`), overshoots for 0.11 s (`out`), and takes 0.32 s to recover.
- **The hips lead.** `LowerTorso` turns first and moves toward the target; the front foot steps with it. An attack that only moves the arm looks weak.
- **The head stays on target.** `Head` yaw is roughly the negative of hips plus chest yaw.
- **`lag`** trails elbows, hands, and the head by 0.02-0.05 s in fast clips and 0.1-0.3 s in idles. That is the overlap; no extra keys needed.
- **Feet are targets, not angles.** Give positions; the tool solves the legs.

## Idle breathing loop

Length 3 s, loop. Keys at 0, 1.5, 3: `UpperTorso` pitches back 1.5 degrees at 1.5 s; `Head` counter-rotates 1 degree so the gaze stays level; both upper arms rotate out 2 degrees, keyed at 1.6 s so they trail the chest. The last key repeats the first exactly (the builder checks this).

## Walk and run cycles

Start from `Walk.json` and `Run.json`: the stance keys use `linear` easing at exactly the movement speed, so the planted foot does not slide. For another speed, change `speed`, the stance distance (speed x cycle length x stance share), and the cycle length together. Then match playback speed to movement speed (or drive a Blend1D graph by speed). Per step: contact (heel down, hips mid), down (hips lowest, knee bent), passing (support leg straight, hips rising), up (push-off, hips highest). Arms swing opposite the legs and trail the shoulders by 1-2 frames.

## Combo attacks

Each hit is its own clip with its own anticipation, sharing a ready pose at start and end so they chain. Gameplay input during the last 30-40% of a clip queues the next one (input buffering); the next clip starts with a 0.05-0.1 s fade. A state machine in an Animation Graph handles the chaining with parameters (`ComboStep`, `IsAttacking`).

## Hit reaction

Direction-aware: pick front, back, left, or right clips from the attacker's direction relative to the target's look vector. 2-3 frame snap away, 0.2-0.4 s recovery, at Action2 so it overrides attack arms. Server decides the hit; clients play the reaction.

## Death

Either a clip (anticipation, fall, floor impact, small bounce, settle) or a ragdoll: set `StarterPlayer.CharacterBreakJointsOnDeath = false` and switch joints to physics per the current ragdoll guidance for AnimationConstraint rigs.

## Tool and object motion

Tool swings: a character clip at Action with the tool welded to the hand; never animate the tool separately with its own physics. Doors and chests: server sets an attribute (`Open = true`); clients tween the hinge with easing (0.4-0.8 s, Quad or Back Out for a small overshoot on chests).
