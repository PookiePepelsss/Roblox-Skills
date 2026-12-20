# Authoring clips

## 1. generate_animation (Studio MCP tool)

Best for full-body character motion. The planner reads the prompt as one character's body motion. Write prompts that state:

- the actions in order ("walks forward, stops, then waves with the right hand");
- counts ("two punches with the left fist");
- where the body goes (in place or travelling, turns and how far, whether it ends where it started);
- which limb;
- style or mood ("tired", "heavy", "sneaky").

Avoid or warn about: objects and scene geometry (mimed only), more than one character, fingers and faces, camera directions. Pass `duration` only when the user asks for a length. Run one generation at a time and expect a few minutes. Results land as a new `KeyframeSequence` under `ServerStorage.RBX_ASSISTANT_ANIMGEN`. External MCP clients also get a published asset in the user's inventory, so confirm before regenerating repeatedly.

After generating, run the polish checklist in `principles.md`. Retiming only (faster or slower) is exact with `KeyframeBuilder.retime`; any other change needs a new generation with a full merged prompt.

| User says | Better prompt |
|---|---|
| "a slash attack" | "a person stands in place, pulls the right arm back over the left shoulder, then swings the right arm hard diagonally down and across, follows through, and returns to a ready stance" |
| "heavy landing" | "a person drops from a jump and lands in place on both feet, bending deeply at the knees with arms swinging down, then stands back up slowly" |
| "victory emote" | "a person stands in place, pumps the right fist into the air twice, then throws both arms up excitedly" |

Never run it against a place the user has not said is safe to change.

## 2. Code-built KeyframeSequence (`assets/KeyframeBuilder.luau`)

Best for precise or mechanical motion and for small additive clips. You write key poses as joint offsets per R15 part, with times, easing, and markers.

- Part names and nesting follow the R15 hierarchy in the builder (`HumanoidRootPart > LowerTorso > UpperTorso > Head`, arms under `UpperTorso`, legs under `LowerTorso`).
- Offsets are rotations (and small translations) relative to the rest pose. Rotation axes depend on each joint's frame: write one test key, preview it, and flip a sign if the limb goes the wrong way before writing the rest.
- Key only the parts that move; key every moving part at the first and last keys.
- Build, then preview in Studio with `KeyframeBuilder.preview` on a test rig (`Animator:LoadAnimation`).

`CurveAnimation` stores one curve per channel and suits fine-tuned curves; the Animation Editor can convert between formats. Use it when the user's pipeline already does.

## 3. Animation Editor plan (user authors)

When the user animates by hand, give them a plan they can key directly:

```
Clip: SwordSlash (Action, no loop, 30 fps, 0.73 s)
f0   Ready: weight on back foot, sword low right
f6   Anticipation: torso coils right 35 deg, sword raised over right shoulder, eyes on target
f9   Strike: snap left, sword through target, front knee bends     [marker: Hit]  ease Out into this key
f11  Impact hold: overshoot 5 deg past f9
f17  Follow-through: sword low left, chest leads, hand trails 2 f
f22  Recovery: back toward ready, ease InOut
Polish: offset shoulder > elbow > wrist by 1-2 f on f6 and f17; settle on f22.
```

## 4. Preview and publish

- Preview unpublished clips in Studio only: `KeyframeSequenceProvider:RegisterKeyframeSequence(sequence)` returns a temporary id for local testing. It does not work in live games.
- Publishing creates an asset the game can use; the user does it from the Animation Clip Editor or the generation result card. In general an animation must be owned by the experience owner (the user or group) to play in that experience; check the current asset permission rules if a published clip will not play.
- Keep the source `KeyframeSequence` in ServerStorage (or the project) so later edits do not start from scratch.
