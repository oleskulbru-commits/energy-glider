# Ride the Dunes — E.O.N. recovery handoff

## Start here

Godot project in `D:\My Games\Ride_the_dunes\energy-glider`, branch `create-try-again-gameplay`. Work from the current working tree. The scene, rift scripts and shaders have uncommitted changes. Preserve them. Check `git status --short` before editing.

**The last request is complete.** The first three travel levels now showcase their matching rift difficulties in order. This is a temporary playtest setup. It works during normal play so the player can test without dying. The user has yet to give feedback on playing all three in sequence.

The next planned work is balancing the three difficulties, then replacing the fixed previews with procedural placement during E.O.N. recovery. Wait for the user's direction. No final spawn rates, cooldowns, tower weighting or rules for overlapping other events have been approved.

## Current playtest

Start a run and glide west (negative X) at 15 m/s or faster along that axis. Each event can trigger once, starting 52 m into its segment. If moving too slowly at that point, it can still trigger farther into the field. Teleporting past a whole field skips its eruption. God mode has tower teleport and invulnerability, so disable invulnerability for death tests.

| Travel level | Trigger X from origin | Difficulty | Primary width cap | Maw weight |
|---|---:|---|---:|---:|
| 1, home to tower 1 | −52 m | 1 — The Fracture | 25 m | 15% |
| 2, tower 1 to tower 2 | −1,052 m | 2 — The Rupture | 33 m | 20% |
| 3, tower 2 to tower 3 | −2,052 m | 3 — The Sundering | 76 m | 50% |

Each field is 800 m along the route and 1,000 m across. There is a 75% chance it opens around the rider and a 25% chance it begins 104 m ahead of the trigger. The cracks follow seeded paths independently of subsequent player steering. Preserve the large scale, the unpredictable layouts and the ability to jump across. Level 1 is the original baseline. Level 3 was deliberately made much more extreme after playtesting.

## Where the rift code lives

- `scenes/game_world.tscn` contains sibling nodes `RiftPreview`, `RiftPreview2` and `RiftPreview3`. The first registers as the glider's collision entry point and routes queries to the others. Removing it alone breaks that arrangement.
- `scripts/world/rift_preview.gd` plans each field, reserves terrain cells, avoids sinkholes, cuts the terrain mesh, schedules updates and handles gap queries. The preview currently uses difficulty as the segment index. Separate these concepts for procedural placement.
- `scripts/world/rift_tear.gd` contains `LEVELS`, the six fracture patterns (Split, Serpent, Fracture, Maw, Fork, Lightning), opening fronts, branching, merging, islands, live mesh and edge data. Level 3 Maws at least 40 m long qualify for islands. Broad sections can contain 2–7 staggered islands. Island dimensions target 3× the original size, bounded by available space, with 4 m bank clearance and 6 m channels along the chain. Single islands remain possible.
- `scripts/world/rift_geology.gd`, `scripts/world/rift_sound.gd` and `shaders/rift_*.gdshader` handle eruptions, debris, falling sand, cliff walls, black depths, audio and shake.
- `scripts/player/glider_player.gd`, `player_health.gd`, `player_effects.gd` and `glider_camera.gd` handle swept crossing checks, landings, fatal falls, impact effects and camera. The fall test samples 12 directions at 1.5 m radius to let narrow cracks support the board. Airborne crossings are safe until touchdown. A reachable wall produces a nose-first crash, a 0.13 s stop, sparks and a drop. Otherwise the board falls freely. E.O.N. drops use nearby safe sand.

## Performance and placement constraints

The original event caused severe stalls. Keep the optimizations in place.

1. Update nearby cuts every frame, throttle distant cuts and skip settled rows. The 3 ms CPU budget per field is soft. Nearby collision takes priority.
2. CPU sand edges drive collision and a small texture. GPU shaders use it to animate the rock walls and falling sand. The sand surface still uses the desert material.
3. Prepare particle groups before activation, cull by patch and lifetime, reduce distant debris and fade fine effects.

Separate 73-rift benchmarks measured roughly 6,733 ms total CPU work originally, about 450 ms after Stage 1 and 304 ms after Stage 2. An offscreen Stage 3 test reduced submitted particles from 65,508 to 15,469 and added 37 draw calls. These are workload measurements, not gameplay FPS. They predate the expanded Level 3 and three-field scene. Recheck startup, memory and frame time before scaling to a full run.

**Important for future placement** — the preview uses a 4 m terrain grid. `scripts/terrain/chunk_builder.gd` changes render density at 5,000 and 9,000 m west. Adapt cutouts and edge heights to the actual grid before placing rifts farther out. Test chunk seams and backtracking. Avoid building every level's meshes at run start. Coordinate with `scripts/terrain/terrain_manager.gd` before chunks are finalized. Keep tower approaches and recovery pickups reachable. No automated test proves every layout is traversable by an unupgraded glider.

## Recovery rules to preserve

- `scripts/game/eon_director.gd` owns the phases. Before the first E.O.N. pickup, death and Try Again return to AWAITING_EON without a horde. Once collected, Try Again enters RESCUE. Respawn at home or the most recent defeated boss checkpoint, every eighth tower. Dying again during rescue leaves the existing E.O.N. in place.
- Death itself does not remove integrity. Full-strength horde damage is 4 percentage points per minute by day and 7 by night. Waiting until dawn costs a flat 20 points, with a red warning and confirmation. Zero integrity ends the run. Meta-progression damage reduction was deferred.
- `scripts/game/rescue_horde.gd` draws from encountered enemies, excluding bosses and Scaras. Inner crawlers stay focused on the E.O.N. Immediate pickup is allowed and clears non-boss enemies. Normal spawning is suppressed during recovery.
- Gliding rewards downhill momentum up to +10 m/s. Airborne LMB adjusts board alignment without changing trajectory. F dives and overrides LMB, S brakes, A/D steer. Hints fade in after 1 s airborne. Landing grades require 3 s airborne. Perfect landings can occur on any terrain and give up to +3 m/s, with no boost charge refund.
- Recovery-only wind tunnels fade after pickup. Tailwind and headwind effects are directional. Persistent sinkholes occur during normal play too. Seven recovery-only mirage trials lead to the Great Jump. Storms and mirages are mutually exclusive.
- Whirlwinds pull, lift and throw the player without damage. Sandstorms disrupt navigation, push the player, clear whirlwinds and wind tunnels, and end on waiting until dawn. The Wrath is recovery-only, at most once before the next pickup. It blocks solar charging, deals 1 damage/s and has 25–40 damage lightning strikes. Every Wrath includes the winding Passage of Grace. Its orientation is independent of the E.O.N.

## Verification and working style

Use PowerShell from the project root. A known working command is

```powershell
& 'D:/Godot/Godot_v4.7.1-stable_win64_console.exe' --headless --log-file "$env:TEMP/eon_verify.log" --script res://scripts/game/verify_eon.gd
```

Other existing checks include `scripts/world/verify_mirages.gd`, `verify_sandstorm.gd` and `verify_whirlwind_field.gd`. Check logs for script errors even if the process returns success.

Temporary probes verified all three triggers, skipped fields after teleporting ahead, lethal gaps in each field, narrow crossings, island support, open channels, crash timing and respawn. They were not added as permanent tests. Offscreen rendering was checked during earlier stages. A full player-controlled three-level run remains unverified.

The user likes to implement one stage at a time, see new effects near the start, playtest and tune before moving on. Keep updates concise. Distinguish measured performance from estimates, and keep preview overrides separate from final gameplay rules.
