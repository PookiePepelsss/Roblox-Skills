# Roblox Skills

Claude skills for Roblox development. Each folder holds the skill's source and a packaged `.skill` file.

| Folder | Skill | What it does |
|---|---|---|
| `Luau Programming` | `roblox-luau-programming` | Writes and fixes strictly typed, optimized, secure Luau: tested save system, cooldowns, state machines, hitboxes, validated remotes, anti-exploit, performance patterns |
| `Luau Reviewer` | `roblox-luau-reviewer` | Read-only audit for dupe exploits, security holes, performance problems, and deprecated APIs; ranked findings with stable IDs |
| `Roblox Testing` | `roblox-luau-testing` | Runs code to prove bugs: automated tests, remote fuzzing, race and dupe tests, DataStore failure simulation, benchmarks, CI |
| `Roblox Networking` | `roblox-luau-networking` | One typed remote registry with schema validation and rate limits, snapshot-plus-delta replication, buffer packing, prediction |
| `Roblox Economy` | `roblox-luau-economy` | Dupe-proof currency and items: atomic idempotent ledger, unique item ids, scam-proof escrow trades, receipts, audits |
| `Roblox Profiler` | `roblox-luau-profiler` | Measures lag, heartbeat drops, ping, and memory leaks with the MicroProfiler and Developer Console, frame-time percentiles, then hands a measured fix plan over |
| `Roblox Migration` | `roblox-luau-migration` | Upgrades old games in safe steps: an automatic codemod for deprecated APIs, strict mode, data-safe save migration, TestEZ to Jest |
| `Roblox Cross-Server` | `roblox-luau-crossserver` | Teleports with ReservedServerId, party teleports, MemoryStore matchmaking and locks, MessagingService events, all idempotent and within limits |
| `Roblox Animation` | `roblox-luau-animation` | 30 ready clips for R15 and R6 made from motion capture, a converter for 2,500 more free recordings, a tool that renders animations to images or video and checks them without Studio, principles and timing tables, Animator playback, Animation Graphs, procedural layers |
| `Roblox VFX` | `roblox-luau-vfx` | 10 ready effects, a tool that renders effects to images or video and checks them without Studio, effect design (beats, layers, color, shape), painted textures, timeline player, camera shake, screen flash |
| `Roblox Combat` | `roblox-luau-combat` | Melee combat from one file per move: animation, effects, hitbox, damage, and reaction rendered together as a video, frame data and stunlock checks, 9 ready moves, server-authoritative combos, blocking, parries, guard break. Needs the animation and VFX skills |

## How they work together

1. **Review** finds issues (`DUP-1`, `SEC-2`, ...) without running anything.
2. **Testing** writes a failing test for each finding and runs it.
3. **Programming** fixes the code, citing the IDs.
4. **Testing** re-runs the tests; **Review** re-checks the changed files.

The specialized skills build or measure one area each and feed the same loop.

## Install

Download a `.skill` file and add it as a skill in Claude (where your plan and organization allow uploading skills), or copy the source folder into your skills directory.

## Editing

Edit the source folder, then run `bash tools/build.sh` to rebuild the `.skill` packages. To add a skill, add a line to `tools/skills.txt`. CI checks that packages match sources, that all skill code passes the linter, that the deprecated-API lists agree, runs each skill's self-test and unit tests, type-checks every module and every complete example in the docs, and checks every animation clip, effect, and combat move.

## Credits

Most animation clips are adapted from motion capture. The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217.

## Limits

The scanners and linters are heuristic. Review and tests reduce exploits; they cannot prove there are none.
