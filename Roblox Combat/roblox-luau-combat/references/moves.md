# Moves

## Fields

Times are seconds from the start of the move, distances are studs, the attacker faces -Z.

| Field | Meaning |
|---|---|
| `name`, `clip` | The move and its clip in the animation skill's `assets/clips/` (or a path) |
| `input` | Button that opens with this move. Omit it for moves reached only through `next`. One opener per button |
| `active` | `[on, off]` for the hitbox. Put `on` where the weapon is just reaching forward, at the clip's `Hit` marker |
| `cancel` | From here the follow-up, a block, or a dash may start |
| `hitbox` | `size` and `offset` of the center, from `HumanoidRootPart` |
| `damage`, `stun`, `push`, `hitStop` | On a clean hit |
| `blockStun`, `guardDamage`, `guard` | On block; `"guard": "unblockable"` ignores block |
| `lunge` | `from`, `to`, `distance`: moves the attacker forward. When the clip's JSON has a `step`, copy it here so planted feet do not skate |
| `effects` | `[{"at", "name", "offset"}]`, played at the attacker's feet, facing their way |
| `hit` | `effect` at the contact point, `reaction` clip on the victim, `shake` |
| `next` | Button to follow-up move |
| `target` | Preview only: distance to the victim |

## Making a new move

1. Copy the nearest move and its clip. Change the pose at contact first: that is the frame players see longest.
2. Preview densely around contact and answer the four questions in `SKILL.md`.
3. Set `active` from what you see, not from the plan. If the blade comes forward at 0.28 s, `active` starts at 0.28.
4. Start a slash effect about 0.03 s before `active` so it peaks on contact. Match its direction: `SlashArc` sweeps with a right-to-left cut, `SlashArcLeft` with the return cut, `SpinArc` all around, `GroundSlam` where the blade lands (use `offset`).
5. Preview the full combo, then once more with `--blocked`.

## Reading `check`

| Line | What to do |
|---|---|
| `[fix]` unknown clip or effect, bad window, missing follow-up | It would fail in game |
| `phantom range` | The box is well past the weapon. First check the pose: usually the wrist or elbow lags so much that the blade is behind the body while the box is live. Give the strike a key pose at contact, cut the `lag` on forearm and hand to about 0.01 s, then resize the box |
| `on hit` / `on block` | Advantage: how much sooner the attacker can act than the victim. Fast moves near 0 on block, heavy moves clearly negative |
| `guaranteed` | The next hit lands before the victim can act. Good inside a combo, bad as a loop |
| `victim gets N ms` | Under about 200 ms nobody can react; it works like guaranteed unless they were already blocking |
| `infinite` | A loop of guaranteed links. Break it: less stun, more push, later cancel, or remove the link. `Fighter` also caps stun, but players should never meet the cap |
| `infinite restart` | The last hit stuns so long that the opener lands again. Shorten its stun or lengthen its recovery |
| `best guaranteed route` | The most damage from one opening, before scaling. Compare it with player health |
