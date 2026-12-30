# Ride the Dunes — E.O.N. recovery handoff

## Start here

Godot project in `D:\My Games\Ride_the_dunes\energy-glider`, branch `create-try-again-gameplay`. Start with `git status --short` and preserve the working tree. At handoff, HEAD was `56a05f8`. The latest quicksand and approach effects are still uncommitted in `scripts/world/falling_pillars.gd`, `scripts/world/quicksand_field.gd`, `scripts/world/verify_pillars.gd` and `shaders/quicksand.gdshader`. Earlier HUD and pillar work is in the recent commits.

**Latest request complete.** The crossing pillar now sheds sand and builds up a low rumble alongside the camera shake. The user liked the fall and softened quicksand edges. The newest audio and dust have passed automated checks but have not been judged in a live playtest. Wait for feedback before changing them. No further feature is pending.

## Active playtest — falling pillar

Start a normal run and ride west (negative X). In `scenes/game_world.tscn`, FallingPillars is enabled and the three ShiftingLabyrinth previews are inactive. The helpful rideable pillar is intentionally disabled with `rideable_enabled = false`. Keep its implementation available. The active crossing is a fixed playtest encounter. It clears during E.O.N. rescue.

| Stage | What happens |
|---|---|
| Reveal | After 8 m west at over 2 m/s westward, a 528 m tall, 44 m wide pillar rises 2,700 m ahead. The crossing is 2,708 m west of the run origin, between towers 2 and 3. Entering the area late can shorten the reveal. Teleporting directly inside the final 200 m skips spawning. |
| Rise | A full 60 seconds from ground to upright. The sandy gray silhouette blends into the haze. A separate stone footing reaches below the distant dunes to prevent a floating base. See `shaders/pillar_stone.gdshader` and `shaders/pillar_silhouette.gdshader`. |
| Approach | Within 420 m of the impact line, the quake grows louder, a lower rubble loop joins it and the camera trembles. Dust spills from pockets along the shaft seams and falls in world space. The SFX reuse `assets/audio/rifts/`. Check audibility, dust visibility and frame rate in play. |
| Fall | At 200 m along the route the seven-second fall locks in, starting no earlier than full height. Backing away cannot postpone it. Boost should give a narrow escape. The collision avoids trapping a board already inside the landing footprint. |
| Impact | Approach effects stop. Impact causes a stronger shake, dust plumes and a delayed crash traveling from the impact line at 343 m/s. The stone holds for five seconds, then sinks over 15 seconds with edge spray. |
| Quicksand | An irregular pool grows along the stone over the first three seconds after impact. It stays after the pillar sinks and clears on reset. No hole, plunge or shortcut. Grounded players slow toward 4 m/s over one second, then 2 m/s after seven seconds. Boost doubles the sustained limits. |

The pool uses the ordinary quicksand shader on streamed sand surfaces. Keep the shoreline formulas in `quicksand_field.gd` and `quicksand.gdshader` aligned. The wider feathered fringe is visual only. Bright strands fade before the underlying color and the noise stays fixed to the ground. The user disliked abruptly cut stripes. Keep ordinary sinkholes intact.

## HUD and gameplay decisions

- `scripts/ui/glider_hud.gd` and `flight_readouts.gd` own the upper-left objective. Keep it empty until piloted horizontal movement with forward, strafe or boost input. Spawn drift alone must not trigger it. The symbol appears, “Retrieve the E.O.N” types out, then a smaller white “E.O.N picked up 0/1” and live distance. The marker and range ping follow. All new instructions use fast typing with UI ticks. Reduced motion skips typing. Live values update silently.
- `scripts/ui/compass_bar.gd` shares outlined diamonds with world markers. Pink marks E.O.N with range, light blue marks the tower roof. Offscreen arrows guide turns. The tower marker appears immediately after pickup, chimes once per new tower and hides inside 40 m. Preserve the matching symbols.
- Give dialogue 2.5 seconds before the tower title and two white subtasks type in. “Tower N reached 0/1” uses the visit record and “Upgrade chosen 0/1” uses successful offer selection. Both are per tower and per life in `scripts/game/run_upgrade_state.gd`. Integrity sits below them. The target follows level progression along X.
- During rescue, timed integrity losses trigger a falling red negative amount and descending two-tone UI alert. Death and waiting costs do not trigger it. See `scripts/game/eon_director.gd`.
- `scripts/ui/flight_projection.gd` and `shaders/flight_gauge.gdshader` draw the thicker HP and boost arcs. Full HP is muted mint, otherwise white. Normal and Wild Regeneration display the actual HP gained that frame as separate fixed green values that rise and fade. Overlap is intentional. The user tried and rejected both counting up and three-second summaries. Tower healing does not produce these numbers.
- Boost percentage is larger with a shadow. Orange means boosting, green recharging, blue full, white partially charged without recharge, red empty or overheated. In `scripts/player/glider_physics.gd`, headwind penalties clear within one second after exit. Tailwind still holds two seconds and fades at 3 m/s per second.

## Latest verification

Run from the project root in PowerShell. These checks passed during the session. The pillar suite was rerun after the latest audio and sand changes. It also explicitly enables the archived ramp for a separate test. The wind-tunnel check was run separately, not the entire glider suite.

```powershell
$godot = 'D:/Godot/Godot_v4.7.1-stable_win64_console.exe'
& $godot --headless --fixed-fps 60 --log-file .godot/pillar-test.log --script res://scripts/world/verify_pillars.gd
& $godot --headless --log-file .godot/eon-test.log --script res://scripts/game/verify_eon.gd
& $godot --headless --log-file .godot/flight-test.log --script res://scripts/ui/verify_flight_projection.gd
```

Check for the explicit pass message and any script errors. The ramp test can warn that triplanar sand ignores height mapping. E.O.N. tests sometimes report a lingering departure sound on shutdown. Headless tests cannot establish visual quality or sound balance.

## Historical rift preview — superseded

The next three sections describe the former fixed preview and earlier benchmarks. The current scene uses `RiftField` and `scripts/world/rift_field.gd` to manage recovery encounters dynamically. Do not restore the old three-node setup based on these notes.

### Former three-level playtest

Start a run and glide west (negative X) at 15 m/s or faster along that axis. Each event can trigger once, starting 52 m into its segment. If moving too slowly at that point, it can still trigger farther into the field. Teleporting past a whole field skips its eruption. God mode has tower teleport and invulnerability, so disable invulnerability for death tests.

| Travel level | Trigger X from origin | Difficulty | Primary width cap | Maw weight |
|---|---:|---|---:|---:|
| 1, home to tower 1 | −52 m | 1 — The Fracture | 25 m | 15% |
| 2, tower 1 to tower 2 | −1,052 m | 2 — The Rupture | 33 m | 20% |
| 3, tower 2 to tower 3 | −2,052 m | 3 — The Sundering | 76 m | 50% |

Each field is 800 m along the route and 1,000 m across. There is a 75% chance it opens around the rider and a 25% chance it begins 104 m ahead of the trigger. The cracks follow seeded paths independently of subsequent player steering. Preserve the large scale, the unpredictable layouts and the ability to jump across. Level 1 is the original baseline. Level 3 was deliberately made much more extreme after playtesting.

### Historical rift code notes

- The old scene used three sibling RiftPreview nodes. The current collision entry point is RiftField.
- `scripts/world/rift_preview.gd` plans each field, reserves terrain cells, avoids sinkholes, cuts the terrain mesh, schedules updates and handles gap queries. The preview currently uses difficulty as the segment index. Separate these concepts for procedural placement.
- `scripts/world/rift_tear.gd` contains `LEVELS`, the six fracture patterns (Split, Serpent, Fracture, Maw, Fork, Lightning), opening fronts, branching, merging, islands, live mesh and edge data. Level 3 Maws at least 40 m long qualify for islands. Broad sections can contain 2–7 staggered islands. Island dimensions target 3× the original size, bounded by available space, with 4 m bank clearance and 6 m channels along the chain. Single islands remain possible.
- `scripts/world/rift_geology.gd`, `scripts/world/rift_sound.gd` and `shaders/rift_*.gdshader` handle eruptions, debris, falling sand, cliff walls, black depths, audio and shake.
- `scripts/player/glider_player.gd`, `player_health.gd`, `player_effects.gd` and `glider_camera.gd` handle swept crossing checks, landings, fatal falls, impact effects and camera. The fall test samples 12 directions at 1.5 m radius to let narrow cracks support the board. Airborne crossings are safe until touchdown. A reachable wall produces a nose-first crash, a 0.13 s stop, sparks and a drop. Otherwise the board falls freely. E.O.N. drops use nearby safe sand.

### Earlier performance and placement constraints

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
