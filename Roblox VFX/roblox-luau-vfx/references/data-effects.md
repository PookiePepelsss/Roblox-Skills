# Effects as data

An effect is one JSON file: emitters, arcs (crescents), bolts (beams), lights, and a timed step list. The same data drives the offline preview, the checks, and the Roblox template, so what you review is what ships.

## Loop

```
python3 scripts/vfxtool.py preview my.json out.png                 # 8 frames, dense at the start
python3 scripts/vfxtool.py preview my.json out.png --light          # daylight background
python3 scripts/vfxtool.py preview my.json out.png --times 0.02,0.06,0.15,0.4
python3 scripts/vfxtool.py video my.json out.mp4 --slow 2          # or .gif
python3 scripts/vfxtool.py check my.json
python3 scripts/vfxtool.py export Effects.luau my.json other.json
```

Needs Python with numpy and opencv. **View the image every round** and ask:

- Can you tell the beats apart: flash, peak, release, fade?
- Is there a direction, or is it a ball of dots?
- Is there dark next to bright, or is everything the same white?
- Is it the right size next to the 5-stud grey block?
- Does the last frame before the end look like a soft fade, not a cut?
- Does it still read with `--light`?

The preview uses stand-in textures and approximate bloom. It is reliable for timing, scale, direction, and color, not for texture detail or the beta `churn` look. Confirm once in a Studio playtest.

## In Roblox

```lua
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Vfx = ReplicatedStorage.Shared.Vfx
local Effects = require(Vfx.Effects)
local VfxBuilder = require(Vfx.VfxBuilder)
local VfxTimeline = require(Vfx.VfxTimeline)

-- Build each template once at startup; VfxTimeline pools the copies.
local specs: { [string]: VfxTimeline.Spec } = {}
for name, data in Effects do
	specs[name] = VfxTimeline.specOf(VfxBuilder.build(data), data)
end

local function play(name: string, origin: CFrame, options: VfxTimeline.Options?): VfxTimeline.Handle?
	local spec = specs[name]
	return if spec then VfxTimeline.play(spec, origin, options) else nil
end

return table.freeze({ play = play })
```

Origins: `HitSpark`, the slash arcs, `ChargeUp`, `EnergyBeam`, `Heal`, `DashBurst` expect the ground point under the character, facing its look direction (they place themselves about 3 studs up). `GroundSlam` and `Explosion` expect the ground point of the impact.

## Fields

`VfxBuilder.luau` documents every field. The ones that shape a look:

| Field | Use |
|---|---|
| `aim`, `spread` | Direction and cone. Aim sparks along the blow, not everywhere |
| `rim` | The emitter repeated on a circle, outward (dust ring) or `inward` (gathering) |
| `velocity: "Parallel"` with `squash` -2 to -3 | Streaks along travel |
| `velocity: "Perpendicular"` with `speed` near 0 | A flat ring facing `aim` (ground shockwave with the default up) |
| `drag` 3-5 | Fast start, sudden slow: reads as force |
| `churn` 0.8-1 | Beta detail, warp, and erosion on smoke and fire |
| `arcs` | Crescent slash: `from`/`to` degrees, `tilt`; open it with `Width0`/`Width1` tweens and sweep it with a `turn` step |
| `emission: 0` | Smoke and debris that darken the background; glows need it |

## Pairing with the animation library

| Clip marker (`roblox-luau-animation`) | Effect |
|---|---|
| `SwordSlash1` `Hit` | `SlashArc` on the swing, `HitSpark` at the contact point |
| `SwordSlash2` / `SpinSlash` `Hit` | `SlashArcLeft` / `SpinArc`, plus `HitSpark` |
| `SwordSlam` `Hit` | `GroundSlam` |
| `PunchJab`, `PunchCross`, `Uppercut`, `Kick` `Hit` | `HitSpark` |
| `CastSpell` `Charge` / `Release` | `ChargeUp` (cancel its handle on release) / `EnergyBeam` |
| `Dash` start | `DashBurst` |

Start `SlashArc` about 0.03 s before the `Hit` marker so the crescent peaks on contact, and add the clip's hit stop on the same frame. A crescent that sweeps against the blade reads as wrong at once: match its direction, and look at both together with `roblox-luau-combat`'s `movetool.py`.
