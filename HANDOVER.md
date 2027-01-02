# Energy Glider handover for new chats

Updated 1 January 2027 · Branch `biomes` · HEAD at handover `c81efc8`

**Keep the Badlands streaming improvements. Keep the original rock friction.** Christer owns glider physics and mechanics. The team is waiting for his explicit approval before changing sandstone grip. The board can still get stuck on some rock faces.

## Start here

Open [project.godot](project.godot) in the existing checkout at `G:\01_projects\energy-glider\energy-glider`. The tested setup is Godot 4.7.2 on Windows, Forward+, D3D12 and Jolt. The working tree contains substantial uncommitted work from several chats. Run `git status --short --branch`, inspect the relevant diffs and preserve unrelated changes. A fresh clone at the commit above will miss parts of the current game.

- **F5** starts the [main menu](scenes/ui/main_menu.tscn). Choose a loadout to enter the continuous 40-tower campaign. The itinerary varies by seed. The editor shortcut **Ctrl+1–9** previews campaign crossings.
- **F6** runs the open scene. For the rock issue, open [Badlands Combat Test](scenes/test/badlands_combat_test.tscn), seed **7241**, Windward Bluffs, Tower **01**. Use **1** to return to that approach and **R** to retry.
- [Flight, visibility and audio](notes/flight-and-audio.md) covers the 200 m high beams, compact night warning, canyon sunset haze, rider motion, enemy clearance and E.O.N. music timing. It includes a playtest route and verification commands.
- [Detailed project notes](notes/HANDOFF.md) cover controls, combat, audio, art, Canyons, earlier investigations and local source assets. See the [biome playtest index](docs/biomes/README.md) and [world generation guide](docs/biomes/world-generation.md) for other routes.

## What changed in Badlands

[The terrain loader](scripts/test/badlands_combat_terrain.gd) runs in the standalone course **and** the [campaign](scripts/terrain/campaign_terrain.gd). Its location under `scripts/test/` is intentional. One worker can now prepare the next tile while Jolt finishes collision batches for the previous hidden tile. The normal completion path releases worker jobs. Requested terrain takes priority. The worker limit, cache size, mesh resolution, collision shapes and glider code stayed the same.

[The streaming benchmark](scripts/test/benchmark_badlands_streaming.gd) checks worker cleanup and collider activation. It reports how early the incoming strip was ready. The two runs below used the **live game with original friction**, seed 7241, at 35 m/s.

| Run | Tiles ready before crossing | Smallest lead | Longest wait for the full terrain window |
| --- | ---: | ---: | ---: |
| Normal | 42/42 | 2.18 s | 34.29 ms |
| Extra 200 ms per job on dense approaches | 42/42 | 0.93 s | 33.88 ms |

All nine campaign transitions passed with boost enabled. These headless tests measure CPU streaming and readiness. Rendered frame pacing still needs a separate test with combat, effects and a matched route. The performance targets discussed here are **1080p at 120 FPS** and **4K at 60 FPS**.

## Sandstone grip is on hold

The snag reproduced without enemies. At 30 m/s, drive squarely into a sandstone face, keep forward held and steer fully left or right. Across 29 matched trials, the board stayed within one metre for 1.68 seconds in **14** runs with original grip and **2** with the experimental patch. The patch gives solid formations a friction of 0.08 while keeping ordinary ground and fitted ramps unchanged. It can carry the board farther up tilted rock and affects other physical objects too.

The patch and its dedicated contact test are **outside the live project**. If Christer approves, review the v2 patch against the current tree and check glancing impacts at boost speed. The earlier patch predates the streaming changes. On this PC, find the review materials under `%USERPROFILE%\.codex\visualizations\2026\12\22\` in the subfolder containing these files.

- `Windward-Bluffs-streaming-review.md` — measurements and test setup
- `Windward-Bluffs-rock-contact-v2.patch` — proposed changes for review
- `Windward-Bluffs-trials-v2.csv` — paired results and exclusions

## Art and gameplay conventions

- Use [30° Auto Smooth](scripts/materials/smooth_normals.gd) and the [surface texel density guide](docs/texel-density.md). Preserve nearest filtering on visible surface maps and pixel effects. The [flight lens](shaders/flight_lens.gdshader) intentionally uses linear filtering.
- For visual-only impact work, start with [player effects](scripts/player/player_effects.gd) and [collision VFX](scripts/vfx/glider_collision_vfx.gd). Reuse the [sand profiles](scripts/vfx/sand_particle_vfx.gd), [effect pixel sizes](scripts/vfx/vfx_pixels.gd) and [intensity levels](scripts/vfx/vfx_intensity.gd).
- Keep [combat, loot and effects randomness](scripts/game/run_random.gd) separate so visual changes cannot alter gameplay rolls.

## Repeat the live checks

Run from the project root in a fresh PowerShell session. The temporary user directory keeps the player's saves separate. Use a real frame cap for streaming so background workers have time to finish.

```powershell
$godot = (Get-Command Godot_v4.7.2-stable_win64_console.exe).Source
$qa = Join-Path $PWD '.godot\handover-qa'
$null = New-Item -ItemType Directory -Force -Path $qa
$env:APPDATA = $qa
$env:LOCALAPPDATA = $qa
& $godot --headless --max-fps 60 --script res://scripts/test/benchmark_badlands_streaming.gd
& $godot --headless --max-fps 60 --script res://scripts/test/benchmark_badlands_streaming.gd -- --slow-builds
& $godot --headless --fixed-fps 60 --script res://scripts/test/verify_campaign_biomes.gd -- --boost
```
