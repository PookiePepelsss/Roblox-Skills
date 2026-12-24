# Motion capture

Real recordings carry what hand-keyed poses miss: weight moving from foot to foot, hips leading the shoulders, uneven timing. Use them for any full-body action, then sharpen the timing for a game.

## Where recordings come from

The Carnegie Mellon database (about 2,500 recordings) is free for commercial use. A BVH copy is on GitHub:

```
git clone --depth 1 --filter=blob:none --no-checkout https://github.com/una-dinosauria/cmu-mocap
cd cmu-mocap && git show HEAD:cmu-mocap-index-text.txt | grep -i kick     # what exists
git checkout HEAD -- data/135/135_07.bvh                                  # fetch one
```

Credit in the game's description when you use it: "The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217." Other BVH files work if they use the same joint names (`Hips`, `Spine1`, `RightArm`, `RightForeArm`, `RightUpLeg`...). Check the license of anything the user did not name.

Good takes: boxing `14_01`, `17_10`; punches `143_23`; karate kicks `135_04`, `135_07`; two-handed sword `02_07`; one-handed sword `02_08`, `02_09`; runs `09_01`, `16_35`, `127_*`; walks with character `105_*`, `142_*`; dive roll `127_24`; falls `90_16` to `90_18`; getting up `140_08`; flips `90_*`, `88_*`; dances `90_30`, `143_35`, `05_*`.

## Steps

1. `mocap.py scan take.bvh` lists the moments when hands and feet move fastest. The number in brackets is studs per second: strikes stand out.
2. `mocap.py sheet take.bvh out.png --from 6 --to 7.2 --view side` and look. Pick the cut: from the start of the wind-up to the end of the follow-through.
3. Write a recipe (fields in the script header; every shipped clip is an example in `assets/mocap-recipes.json`) and `build` it.
4. `animtool.py preview` at 12 frames or more, both views, then `video`. Fix and rebuild. Two or three rounds is normal.
5. For attacks, put the clip in a move and preview it with `roblox-luau-combat`: that shows whether it connects.

## Timing for games

Recordings are honest, games are punchy. With `warp`: keep the wind-up close to real speed but cut it short, play the strike 1.3 to 2 times faster, hold the contact for 2 or 3 frames, then let the recovery run at normal speed. Put the `Hit` marker where the limb or blade is furthest forward, measured on the finished clip.

## What goes wrong

| Looks like | Fix |
|---|---|
| Facing the wrong way at contact | `aim` with the striking limb and the contact time |
| Leaning forward all the time | `posture` a few degrees higher, or negative if it leans back |
| Tiny steps | `stride` 1.3 to 1.5, then a higher `speed` |
| Feet skating in an attack | Move the character by the clip's `step` in the game |
| Blade points backward | The other hand is nearest the blade: change `sword`, and `mirror` if the user wants it right-handed |
| Loop jumps | Longer `blend`, or a cut that starts and ends on the same foot |
| Idle too still | A breathing layer in `keys` |
| Long boring tail | End the cut earlier; the track's fade does the rest |
| Actor does a T-pose | The first frame of many files; never cut from 0 |
