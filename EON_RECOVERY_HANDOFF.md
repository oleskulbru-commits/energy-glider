# Ride the Dunes — E.O.N. recovery handoff

## Start here

Open the Godot 4.7.1 project in `D:\My Games\Ride_the_dunes\energy-glider`. Branch `create-try-again-gameplay`, HEAD `6889c16` at handoff. Run `git status --short` first. Preserve the uncommitted gameplay, physics, menu and wind changes, the untracked scripts and their .uid files, and the intentional quarter-pipe deletions. No commit was requested.

**Current focus — Fallen Causeway III, game level 7.** Each of the three Causeways now picks one of six personalities independently from the world seed. Six L7 God Mode starts below LEVEL 7 - CAUSEWAY III select the personality and put the rider at a signature feature. The ordinary level start preserves the approach. The second and third stages topple on approach. Cleared spans and attached arches, bowls or island chains descend together over nine seconds. The collapse starts 85 m past a span in The Crossing, 75 m in The Archipelago, 48 m in The Raceway, 72 m in The Playground, 42 m in The Shattering and 65 m in The Labyrinth. In the three island layouts, selected transfer stones also shake and sink after contact. After 0.65 s they descend slowly for two seconds before plunging. See `scripts/world/verify_third_personalities.gd` for mirrored starts, collapse, moving island jumps and final recovery checks. Live tuning pending.

**Fallen Causeway II, game level 6.** One encounter personality is selected from the world seed independently of Causeway I. Six L6 starts under LEVEL 6 - CAUSEWAY II let you playtest the same names. The Crossing includes both mixed impacts. The Archipelago links lanes with island chains. The Raceway has continuous pipe runs. The Playground pairs tilted bowls with banked and curved pipes. The Shattering combines broken pipes, fractured islands and a falling pipe. The Labyrinth links three lanes with four arches and alternate island paths. The original pipe, arch and mixed-impact shortcuts force The Crossing so they always work. See `scripts/world/verify_second_personalities.gd`. Live feedback pending.

**Fallen Causeway I, game level 5.** The ordinary start selects an encounter personality from the world seed. God Mode has six L5 starts directly below LEVEL 5 - CAUSEWAY I. The Crossing emphasizes intersections, The Archipelago uses flat island transfers, The Raceway has broad continuous lanes, The Playground emphasizes tilted bowls, The Shattering has fractured transfers, and The Labyrinth combines an island branch with a bowl connector. No new structures or per-route personalities. Counts depend on clearance and available placement sites. Legacy layout buttons still use the original test setup including the sinking island. See `verify_personality_plans.gd` and `verify_personalities.gd` in scripts/world. Live playtesting remains.

**Earlier playtest — Fallen Causeway II, game level 6.** In God Mode pick **L6 - FALLING HALF PIPE** and ride forward. The user rejected a smooth, purpose-built tunnel. The pipe now falls intact, snaps on the pillar, throws dust and chips, and settles in two pieces with jagged ends resting on opposite shoulders. The pillar stays open to the sky. The uphill pipe ends at the break. There is no continuous upper deck, collision ceiling or wind across the gap. Approach the accessible half via the dune on the inner side. The user has yet to judge this revision. Wait for their feedback. No new asset is queued.

**Keep the opposite crossing.** The user liked **L6 - FALLING RIM PILLAR**. Here a pillar fractures over both rims of a straight half pipe. Ride underneath in the channel or across the upper stone. This is in stage one of Causeway II. The falling half pipe is in stage two. In The Crossing each occurs once on the continuous outer lane, which can be mirrored. The shortcuts place the rider upstream with the lower route ready. Moving toward the crossing triggers the fall. Select the shortcut again to reset.

## Active playtest — Fallen Causeway

Ride west (negative X). In `scenes/game_world.tscn`, FallenCauseway is active and the old FallingPillars racing encounter is disabled. Leave it disabled. The three Causeways moved to levels 5–7 to allow the full layout size, up to 1,000 m across. Preserve the slow distant rise, solid sides in quicksand, recovery dunes and separate rideable shapes.

| God Mode start | What to try |
|---|---|
| LEVEL 5 - CAUSEWAY I | Seeded pillar routes, split bowl, intact bowls and flat, tilted and fractured islands. The sinking island with shake is a playtest override (`TEST_SINKING_ISLAND`). L5 - BOWL CHAIN, DETOUR and CONNECTOR have individual starts. |
| LEVEL 6 - CAUSEWAY II | Two stages. Pipe and arch counts depend on personality. Pick L6 - HALF PIPE followed by style and 1 or 2. Also try L6 - BROKEN ARCH, OFFSET ARCH and the two new crossings above. |
| LEVEL 7 - CAUSEWAY III | Three stages with advancing collapse. Try L7 - THE ARCHIPELAGO for sinking jumps and L7 - THE SHATTERING for the fastest collapse. |

### Decisions and code map

- `scripts/world/fallen_causeway.gd` owns reveals, landings, dunes, surface queries and teleports. `causeway_plan.gd` generates the routes. `causeway_crossing.gd` handles ordinary pillar crossings with a 50/50 roll between a cracked bridge and a displaced fracture. Keep the direct edge contacts, without support posts.
- For the latest crossings, see `_make_reveal`, `_tip_across`, `_update_rim_pillar` and `_update_overhead_pipe`. Extra stones belong to `preview.stones`, outside the indexed route spans. Identify the continuous lane by the absence of a launch rise. Recovery entries belong to landing spans. Check both mirrored layouts after placement changes.
- `causeway_half_pipe.gd` owns the channel mesh, collision and flow. The special overhead pipe uses `snap` and `settle`. The ordinary broken variant loses one side for a stretch. Keep the remaining lane rideable. The user dropped quarter pipes, broken rings, spirals, twisted and sinking pipes.
- The split bowl has BLOCK, LAUNCH and SINK center fragments. Keep the trapped-hole variant removed. The separate bowl detour intentionally replaces missing pillar stone. See `causeway_bowl.gd`, `intact_bowl.gd`, `stone_island.gd` and `broken_arch.gd`.
- Preserve speed across sloped joints and natural lip takeoffs. Watch for upward suction, extreme launches, immediate grounding and sideways pushes. See `scripts/player/glider_player.gd` and `glider_physics.gd`. Wind should favor the rider before arrival. See `scripts/vfx/wind_tunnel.gd` and `shaders/wind_tunnel.gdshader`.
- `scripts/ui/god_mode_menu.gd` uses CAUSEWAY_START + 20 for the rim pillar and + 21 for the falling pipe. Keep `scripts/ui/verify_god_mode_menu.gd` in sync with the picker count.

## Causeway verification

The final fracture passed `verify_overhead_pipe.gd` on both mirrored layouts, including the approach, open center, shoulder contacts and riding up from the dune. All eight ordinary half pipes passed. One half-pipe run reported a resource still in use on exit and the rerun exited cleanly. The rim crossing and God Mode menu passed earlier in the session. The full suite was not rerun after the final fracture. Headless checks cannot judge the look of the break, camera framing, sound or feel.

Run from the project root in PowerShell. Check the explicit pass messages and logs for script errors even on exit code zero.

```powershell
$godot = 'D:/Godot/Godot_v4.7.1-stable_win64_console.exe'
foreach ($test in 'overhead_pipe','rim_pillar','half_pipes') {
    & $godot --headless --fixed-fps 60 --log-file ".godot/$test.log" --script "res://scripts/world/verify_$test.gd"
}
```

Other relevant checks in `scripts/world` include `verify_causeway.gd`, `verify_causeway_crossings.gd`, `verify_causeway_edges.gd` and `verify_broken_arch.gd`. Preserve the older E.O.N. and HUD decisions below.

## HUD and gameplay decisions

- `scripts/ui/glider_hud.gd` and `flight_readouts.gd` own the upper-left objective. Keep it empty until piloted horizontal movement with forward, strafe or boost input. Spawn drift alone must not trigger it. The symbol appears, “Retrieve the E.O.N” types out, then a smaller white “E.O.N picked up 0/1” and live distance. The marker and range ping follow. All new instructions use fast typing with UI ticks. Reduced motion skips typing. Live values update silently.
- `scripts/ui/compass_bar.gd` shares outlined diamonds with world markers. Pink marks E.O.N with range, light blue marks the tower roof. Offscreen arrows guide turns. The tower marker appears immediately after pickup, chimes once per new tower and hides inside 40 m. Preserve the matching symbols.
- Give dialogue 2.5 seconds before the tower title and two white subtasks type in. “Tower N reached 0/1” uses the visit record and “Upgrade chosen 0/1” uses successful offer selection. Both are per tower and per life in `scripts/game/run_upgrade_state.gd`. Integrity sits below them. The target follows level progression along X.
- During rescue, timed integrity losses trigger a falling red negative amount and descending two-tone UI alert. Death and waiting costs do not trigger it. See `scripts/game/eon_director.gd`.
- `scripts/ui/flight_projection.gd` and `shaders/flight_gauge.gdshader` draw the thicker HP and boost arcs. Full HP is muted mint, otherwise white. Normal and Wild Regeneration display the actual HP gained that frame as separate fixed green values that rise and fade. Overlap is intentional. The user tried and rejected both counting up and three-second summaries. Tower healing does not produce these numbers.
- Boost percentage is larger with a shadow. Orange means boosting, green recharging, blue full, white partially charged without recharge, red empty or overheated. In `scripts/player/glider_physics.gd`, headwind penalties clear within one second after exit. Tailwind still holds two seconds and fades at 3 m/s per second.

## Earlier E.O.N. and standalone pillar verification

Run from the project root in PowerShell. These checks passed in an earlier session. The pillar suite was rerun after the latest audio and sand changes. It also explicitly enables the archived ramp for a separate test. The wind-tunnel check was run separately, not the entire glider suite.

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

Historical rift probes verified all three triggers, skipped fields after teleporting ahead, lethal gaps in each field, narrow crossings, island support, open channels, crash timing and respawn. They were not added as permanent tests. Offscreen rendering was checked during earlier stages. A full player-controlled three-level run remains unverified.

The user likes to implement one stage at a time, see new effects near the start, playtest and tune before moving on. Keep updates concise. Distinguish measured performance from estimates, and keep preview overrides separate from final gameplay rules.
