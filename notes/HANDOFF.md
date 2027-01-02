# Energy Glider handoff · 1 January 2027

**New chats** — Start with the [project handover](../HANDOVER.md) for current decisions, Badlands streaming results and the sandstone friction change awaiting Christer’s approval. The notes below give more detail on the campaign and earlier work.

[Design decisions](#ground-rules-and-unresolved-decisions) · [World generation](#campaign-and-world-generation) · [Playtests](#where-to-test) · [Canyons](#canyons-in-detail) · [Combat and audio](#player-menus-combat-and-audio) · [Latest fix](#latest-rendering-fix) · [Tests and performance](#verification-and-performance) · [Review files](#review-files-on-this-pc)

## Start here

**Open the existing checkout at `G:\01_projects\energy-glider\energy-glider` on branch `biomes`.** Godot 4.7.2, Forward+, Windows. At handoff, HEAD was `c81efc8` and the working tree held hundreds of unstaged and untracked changes. A fresh clone of the branch would miss substantial work, including scripts, scenes, animation resources and mesh bakes.

Run `git status --short --branch` and inspect the relevant files before editing. Keep existing changes, including work from other conversations. Avoid resetting, cleaning or bulk-staging the tree. The older request to replace this branch from dev is historical. Christer's glider physics branch has **not** been merged here as part of this conversation.

**Latest rendering fix** — Fog exposed rectangular billboards around bullets and the laser drone's sight. The red warning line could disappear even while the rectangle remained visible. Both are fixed and covered by a rendered regression test. The preceding change tightened long procedural canyon straights, especially the run to Tower 07 in The Abyss.

**Good first playtest** — Run [Canyons Combat Test](../scenes/test/canyons_combat_test.tscn) with **F6**, seed **7241**, **Generate Route** on, first tower **1**, tower count **8**. Pick a rifle in the loadout or use God Mode. From the descent, press **Page Down** four times, waiting for each checkpoint to load. Ride toward Tower 07. Check the narrowed banks at speed, the open fighting space, jump entry and tracer visibility against shadow and sky. This is a suggested review. The next design task is open.

## Ground rules and unresolved decisions

- Preserve the fast, responsive feel of a hovering board. Steering should stay available during scrapes and boost. Preserve the option to ride low, take a high line or jump over a swarm.
- Aim for **stable 60 FPS in heavy combat at 1080p** while retaining enemy counts, material detail and effects. Check slow frames and playtest footage alongside averages.
- Keep the Martian desert and deliberate pixel detail. The broad experimental color grade was reverted in **all five biomes**. Later local lighting, mesh and fog work remains. See [surface texel density](../docs/texel-density.md).
- The original Dunes and the eight-tower Badlands, Canyons and Salt Flats courses are the user's approved quality references. Fractured Wasteland has separate ongoing work. The **Sun Eater** is placeholder content. Leave its design and death sequence alone unless explicitly reopened.
- Christer should be able to change biome order, lengths and difficulty. Coordinate glider changes with his physics work. An earlier comparison found overlapping edits. Recheck both branches when integration is requested, preserve his movement improvements and retest contact response, landing feedback and tower exits.
- The user prefers judging changes in the real game. For comparisons, match seed, camera, time of day and loadout. Show both travel directions for crossings. Include actual game audio for impact reviews and identify staged shots.

## Campaign and world generation

**F5** goes from [the live menu](../scenes/ui/main_menu.tscn) through loadout into [main](../scenes/main.tscn) and [GameWorld](../scenes/game_world.tscn). The continuous campaign is already integrated on `biomes`. It preserves the glider, enemies, clock, health and upgrades across boundaries, including riding back the other way.

- **40 towers, two visits per biome.** Dunes opens at the hangar. All five appear in towers 1–16. The remaining 24 fund a second rotation. The editable opening budgets in [campaign_biomes.tres](../resources/campaign_biomes.tres) are Dunes 3, Badlands 3, Canyons 4, Salt Flats 3 and Fractured Wasteland 3. Randomize Layout and Return Visits are on. Actual order, counts, regional mixes and landmarks vary by seed. Keep the first visit in Dunes.
- **Play, New Game and Restart Run** roll a fresh seed in editor and export. **Try Again after death** keeps the same seed. See Godot Output for the seed and itinerary. Session data lives in `user://run_session.cfg`.
- [World generation](../docs/biomes/world-generation.md) explains the editable itinerary, region rules and tests. [WorldGenerator](../scripts/game/world_generator.gd) and [BiomeRoute](../scripts/game/biome_route.gd) plan visits. [Campaign terrain](../scripts/terrain/campaign_terrain.gd) streams them. Progress goes west along negative X. Use `terrain.region_at_x(x)` for physical terrain, where null means Dunes, and `terrain.plan.for_tower(n)` for progression. Several files under `scripts/test/` and `shaders/test/` also run in the main game.
- **Crossings** share terrain profiles, patchy material transitions and local dust. Exposed sand uses the Dunes surface. Fractures fog, distant ground coverage and the Badlands–Salt Flats seam on seed **1100** received specific fixes. Editor **Ctrl+1–9** places the rider 192 m before each campaign join. This skips progression and disables records and the final Vestige deposit for that run.
- **Tower exits** use [CampaignDepartures](../scripts/terrain/campaign_departures.gd) and [departure corridors](../scripts/terrain/departure_corridors.gd) for numbered and bonus towers in every biome. Both dawn and keep-going options preserve approach speed, put the rider 25 m beyond the tower and align the camera with a safe heading. Protect 200 m ahead and 12 m to either side. Numbered X positions stay fixed. Bonus sites can move within the leg. Recheck seed **524849132** at Badlands tower 22 and bonus 1022, and **792512345** at Fractures tower 25 and bonus 1023.

### Where to test

[Biome playtest index](../docs/biomes/README.md) lists the five main combat scenes. Use **F6**, choose loadout or God Mode, **1–8** for towers, **R** for local retry and **Esc → Restart Run** for a new loadout.

| Scene or biome | What to look for |
| --- | --- |
| [Dunes](../scenes/test/dunes_combat_test.tscn) | Pure sand and weathered stretches blend within each visit. Same tint and height. **V** cycles blended, pure and weathered for comparison. Warm rolling sand. |
| [Badlands](../scenes/test/badlands_combat_test.tscn) | Open mesas, arches, climbable plateaus, rust dust. The boost-and-turn landing that launched the board near Tower 2 was corrected. [Design notes](../docs/biomes/badlands.md). |
| [Canyons](../scenes/test/canyons_combat_test.tscn) | Tall connected walls, banked turns, forks, low streaming dust, optional high routes. Generated by default. Disable Generate Route on SubViewport → Course → TerrainManager for the original course. |
| [Salt Flats](../scenes/test/salt_flats_combat_test.tscn) | Pale curtains, dust devils, reflective brine and waterworks. Stars remain overhead and are explicitly excluded from the reflection sky. [Design notes](../docs/biomes/salt-flats.md). |
| [Fractured Wasteland](../scenes/test/fractured_combat_test.tscn) | Broken basalt plates, chasms, shelf and jump paths, darker gusts. Falls remain lethal. [Bridge and lighting notes](../docs/biomes/fractured-wasteland.md). |
| [Transition tester](../scenes/test/biome_transitions_test.tscn) | All 20 ordered pairs. Start 300 m before a crossing. **T** cycles noon, sunset and night. **R** retries. **H** hides the overlay. Combat is off. |
| [World browser](../scenes/test/procedural_world_test.tscn) | Pick a generated tower and loadout. **N / Shift+N** changes seed. This browser loads separate scenes between visits. Use F5 for continuous streaming. |

## Canyons in detail

[The canyon guide](../docs/biomes/canyons.md) covers the geometry, cliff scans, Godot and Blender baking steps, legacy course and procedural controls. The default generated seed **7241** has five regions. The Descent opens and The Abyss closes. The Narrows, The Fracture and The Spires can shuffle or be omitted on other visits. Fit features to the available sections and respect tower and boss clearances.

| On seed 7241, eight towers | Review |
| --- | --- |
| Page Up / Home, End / Shift+End | Arrival from the dunes, descent, exit and reverse view 1.12 km beyond it. Check distant cliff shapes, mesh fade and ground seams. |
| Page Down ×3 from the descent | The Spires. Compare the weaving shortcut with the broad bank. Nearby sandstone and distant crowns share seeded placements. |
| Page Down ×4 | The Abyss. Two staggered bank projections interrupt the long straight before Tower 07. The measured example narrowed from about 275 m to 169 m at the pinch, reopening for combat. |
| J / Shift+J | Next cliff jump / retry. Short sandy takeoffs are cut into existing walls. The three reference ramps are 102, 108 and 105 m long. |
| Home then V ×3 / Home then B ×2 | Ride above or below the same natural bridge. Check hover support, headroom, lighting, smoke and frame times. |
| N / Shift+N, T | Next / previous seed, or cycle 2, 4, 8 and 12 towers with the same seed. |

**Layout.** [Procedural plan](../scripts/test/procedural_canyons_plan.gd) → [grades](../scripts/test/canyons_grade.gd) → [terrain height](../scripts/test/canyons_height.gd), [rock placement](../scripts/test/canyons_scatter.gd) and [bridge](../scripts/test/canyons_bridge.gd). The latest `Basin.shape_banks()` pass samples asymmetric banks every 4 m after grades are known. The deepest constrictions remove about 37–39% of the width. They alternate sides unless a jump needs its bank. The shared profile keeps terrain, collision, dressing and skyline aligned. Preserve the open pocket around 10.8 km on the reference course.

**Lighting.** Four Quixel surfaces supply sandstone, layered rock, eroded seams and rocky sand. The bake covers bank profiles, bridge orientations and spire shade. Rebake affected profiles when geometry changes. Sun shafts split into uneven rays with wind-driven noise and grains. The chosen strength was 75% of the earlier version, warm like the lit sand. Respect time of day and local darkness. The standalone course uses direct sun and a fixed clock. F5 uses softer reflected light and the campaign clock.

**Contacts.** [Canyon contact](../scripts/player/canyon_contact.gd) handles glancing deflection, head-on stops with a small rebound, steep faces and raised support. Keep the sail clear of collision. Retain both bridge surfaces. The pass left HP and enemy ramming rules alone. See [player effects](../scripts/player/player_effects.gd) and [surface-dependent collision VFX](../scripts/vfx/glider_collision_vfx.gd) for recoil, camera shake, sparks, chips, dust, flashes and scrapes. This checkout also contains newer shared effects and terraforming work from outside the canyon pass. Inspect before changing them.

**Heavy landings.** At 6 m/s or more into the surface, [the landing wave](../scripts/player/landing_sand_wave.gd) and [hover audio](../scripts/audio/hoverboard_audio.gd) play a 1.2 s catch, compression and reset. The ring reuses the rocket sand wave, caps at a 4 m radius and follows elevated support. Keep light landings shorter.

## Player, menus, combat and audio

- **Controls.** The current [input map](../project.godot) uses RT throttle, LS steering only, B brake, **X boost**, LT aim, RS camera, A jump and Y cycle view. Strafing was removed. RB/R1 boost with automatic full throttle was discussed and remains an option. Keyboard defaults include W, A/D, S, Shift and Space. The persistent F1 / View controls shortcut above the compact weapon icons opens keyboard/mouse and controller diagrams. The matching aim hint is temporary. Keep explicit LVL labels for up to four weapons and the slim compass with bold letters.
- **Title and music.** The [live sunset menu](../scripts/ui/menu_sunset.gd) uses the in-game world, aligned towers, sun peeking by the left tower, idle Eve on the right third, raised sail and gentle board movement at normal world speed. No fairy dust. Slower arm motion and occasional head turns were intentional. Hair, jacket and sail respond to wind in the menu and game. Desert ambience and the 4:35 Martian Main Theme lead into gameplay. Loadout selections share the standard cue.
- **Audio workflow.** The user has Suno Pro. Suno and ElevenLabs were connected during this conversation. Check current availability when needed. ElevenLabs supplied the replacement Eve recordings. The opening takes are `eon_1.wav` and `eon_4.wav` in [the dialogue verification](../scripts/audio/verify_eve_dialogue.gd). The menu uses `assets/audio/ui/martian_main_theme.mp3`.
- **Towers and sky.** Home, numbered and bonus towers have solid collision. Upgrade towers have floodlights and a stronger distant amber glow all around the control room, without rotating beams. See [tower lighting](../docs/tower-lighting.md). The board projector has cyan hotspots and violet edges. Regular nights were darkened to match the boss-induced night while keeping stars bright. Camera-motion cloud shimmer was addressed with TAA retained.
- **Health and voice.** Damage adds glider wear, sparks, sail tears and blood on Eve. Healing reverses it. Under 25% HP, smoke, intermittent sparks, red pulses, selective desaturation, heartbeat and muffled game audio intensify. Eve reacts on damage. The first E.O.N. pickup randomly plays “Forty towers. How hard can it be?” or “Alright. Let's chase the sun.” Retry dialogue has separate handling.
- **Enemies.** Charger, crawler and leaper received distinct blended motion sets, including feral emergence, weighty gallop, fast scuttle, bite and spring-loaded leap. Animation changes were intended to preserve movement speed and damage timing. The leaper was scaled down 25% and now has translucent air trails. Regression coverage includes torso hitbox alignment, single-hit leaps, terrain clearance, stun/knockback, critical debris and arena drift. Flying crawler and charger parts leave tapered purple trails and a landing splatter.
- **Feedback.** Added tower impact/departure, Vestige pickup, Shockwave Shield, Phantom, Emergency Protocol, Vampirism, Tesla stun, Night Scarab death, Chain Reaction grouping and regen feedback. Tesla sparks now survive the bolt's removal. [Auto laser](../scripts/weapons/auto_laser.gd) reacquires safely when its target is freed. Explosions have stronger shake.

### Latest rendering fix

[Rifle and shotgun tracers](../shaders/rifle_tracer.gdshader), rifle flashes, laser heads and lenses opt out of fog on their additive geometry. [Drone sight](../shaders/drone_laser_sight.gdshader) uses a screen-scaled red core with premultiplied alpha plus additive dust and discharge. The line remains readable with zero sand or a bright sky. [Drone optics](../scripts/vfx/drone_laser_optics.gd) still controls charge, blink, firing and cancellation. Depth testing remains active.

[The rendered test](../scripts/vfx/verify_vfx_intensity.gd) samples glint, background, both rectangle margins and a red sight 120 m away against white. The original shaders failed all four targeted checks. The fixed version passed on Godot 4.7.2 Forward+ / D3D12, alongside the rifle, shotgun, combat drone and VFX pixel checks. Staged canyon shots also confirmed near and distant visibility. Headless mode skips the rendered assertions.

## Verification and performance

Run from the project root in PowerShell. Choose the checks relevant to the change. Use a separate Godot user data directory for campaign/menu tests so they leave the player's saves and seed alone.

```powershell
$godot = (Get-Command Godot_v4.7.2-stable_win64_console.exe).Source

# A graphics device is essential for the tracer regression.
& $godot --fixed-fps 60 --script res://scripts/vfx/verify_vfx_intensity.gd

# Layout, rock contacts, both levels of the bridge, jumps and tower safety
& $godot --headless --fixed-fps 60 --script res://scripts/test/verify_biome_route.gd
& $godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyon_contacts.gd
& $godot --headless --fixed-fps 60 --script res://scripts/test/verify_procedural_canyons.gd -- --vertical
& $godot --headless --fixed-fps 60 --script res://scripts/test/verify_tower_departures.gd
```

For broader coverage, use `verify_procedural_canyons.gd` with no extra flag and with `-- --drive`, plus `verify_world_generator.gd`, `verify_campaign_biomes.gd` and `verify_campaign_runs.gd` in `scripts/test/`. Run `verify_canyons_combat.gd` on Forward+ for skyline, light and fade checks. Other useful suites include `scripts/test/verify_glider_collision_vfx.gd`, `scripts/player/verify_glider_sand.gd`, `scripts/audio/verify_hoverboard_audio.gd` and `scripts/input/verify_controller.gd`.

**Historical evidence from this conversation.** These are earlier results on particular revisions. Recheck after merges or terrain changes.

- Tower safety covered 1,280 numbered exits, 266 bonus exits and 33 driving trials with combat disabled. The later straight pass reported 2,356 route checks, 512 campaign seeds, both drive lines, vertical routes and departures passing.
- Startup work moved terrain, HUD and tower shield preparation into loading. The bridge investigation addressed terrain streaming, missile retargeting and overlapping rocket smoke. [Rocket smoke](../shaders/rocket_smoke.gdshader) skips expensive lighting on nearly transparent edges.
- In the four-run 1080p smoke comparison on RTX 4070 / Ryzen 7 5800X, under-bridge FPS rose from 92.6 to 97.2 and full-route rendered 1% lows went from 57.3 to 59.8. Peak enemies stayed at 33. One 30.9 ms bridge-exit hitch remained. The isolated Godot 4.8 comparison still showed a terrain-boundary hitch. The working project stayed on 4.7.
- **Open performance question** — Profile mesh uploads and collision creation at chunk boundaries before attributing the remaining hitch to either. Use the same route, resolution, camera, build and enemy pressure. Avoid competing playtests. [Late combat benchmark](../scripts/test/benchmark_late_combat.gd) is a separate general stress test. Headless results only measure CPU-side work.

## Review files on this PC

The following files were available locally at handoff. They are outside Git.

**Source and capture root** — `G:\01_projects\46_energy_glider_game`

- `Canyon-Clips\Tracer-Review\` — `ref_old.png` and `ref_new.png` isolate the boxes. `scene2-before-28.png`, `scene2-after-28.png` and `scene2-after-97.png` are staged in-game comparisons.
- `Canyon-Clips\Collision-Review\Canyons-Collisions.mp4` — five real-time contacts with game audio. For the newer landing sound, use `Canyon-Clips\Collision-Review\Hover-Recovery\Sound\Landing-Sound-Comparison.mp4`.
- Editable Blender sources in `enemies\charger\charger_animated_v001.blend`, `enemies\crawler\crawler_animated_v002.blend` and `enemies\leaper\leaper_animated_v002.blend`. Runtime animation resources are in `resources/anims/` in the game project.

**Local review archive** — `C:\Users\olema\.codex\visualizations\2026\12\18\01a28af0-e506-7741-a839-3bbec14358e8`

- `abyss-banks.html` — Tower 07 before/after. `biome-crossings.html` — crossing review. Older visual studies may show superseded art.
- `generation_audit\tower-departures.md` — failed seeds and measured exit distances.
- `canyon_elevation\stone-light\underpass\` — `Canyon-bridge-profile.zip` and `smoke\Canyon-rocket-smoke.zip`. The engine comparison is in `eng48\Godot-4.7-vs-4.8-Canyon.zip`.
