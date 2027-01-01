# Energy Glider handover · Flight, visibility and sound

1 January 2027 · [Project handover](../HANDOVER.md) · [Campaign notes](HANDOFF.md) · [F6 scenes](../docs/biomes/README.md)

**Where this chat stopped.** The glider has high beams, the night warning fits its text and sunset haze respects the canyon walls. These changes were local on `biomes` at handover. The last review used Godot 4.7.2 Forward+ on Windows. No commit, push or branch change was made for this pass. Check the working tree before building on it.

## What to check on the next ride

1. **Approach the canyon from the dunes at sunset.** The cliffs should stay warm and distinct, including the strip of sand at their feet. The sky can still be blue around the setting sun. The most distant rock fades into that sky.
2. **Watch the compass at nightfall.** “Night has arrived. Get to an upgrade tower or face the darkness.” should appear on a single line below the compass and clear after three seconds. Try the largest HUD setting with the boss bar visible.
3. **Ride up a dune and approach a tower in darkness.** Look for light on the rising slope and the tower legs as well as the sand near the board. Bank left and right. The light should follow steering and terrain pitch while resisting roll. It should fade out at dawn.

The comparison used a **staged campaign route** with seed `2103670233`, four Dunes towers followed by four Canyons towers, and the Failed Terraforming sky. Normal F5 runs randomize the route. For a quick alternative, open the [transition tester](../scenes/test/biome_transitions_test.tscn) with **F6**, choose Dunes → Canyons and press **T** to cycle lighting. Use F5 for the natural nightfall event.

### Where the fixes live

| Area | Implementation and reason |
| --- | --- |
| Headlights | The [glider skin](../scenes/player/the_glider_skin.tscn) uses [high_beam.res](../assets/vfx/glider/high_beam.res). The maximum spotlight range went from 120 m to 200 m. Actual visibility depends on the slope. The [baker](../scripts/tools/bake_glider_high_beam.gd) puts a symmetric cyan core across the horizon with violet edges. Raising range alone left the old cutoff in place. [GliderHeadlights](../scripts/player/glider_headlights.gd) still controls levelling and night activation. |
| Night warning | A wrapping label could reserve a line per word during initial layout and leave a 339 px tall panel. The [HUD scene](../scenes/ui/glider_hud.tscn) and [layout code](../scripts/ui/glider_hud.gd) now fit the final text. [Flight HUD styling](../scripts/ui/flight_hud_style.gd) supplies the padding. The panel measured 500 × 34 logical pixels at 100% HUD scale on a 1920 × 1080 canvas. [NightSurvival](../scripts/world/night_survival.gd) owns the message. |
| Canyon haze | [Distant atmosphere](../shaders/distant_atmosphere.gdshaderinc) limits the blue scattering and solar halo on [canyon headlands](../shaders/test/canyons.gdshader). The glow returns over the final 1,900–2,380 m distance band. [Distant dunes](../shaders/distant_dunes.gdshader) blend the same effect near the canyon mouth. The sky and Fractured Wasteland retain their own appearance. |

**Local evidence.** The ignored folder `.godot/canyon-dusk-qa/` held the paired `flight-crest-low.png` and `flight-crest-high.png`, the corresponding `flight-tower-*` pair, `flight-notice.png`, `flight-approach.png` and `flight-far.png`. These are staged captures with the board held still. The project runs without that folder.

## Gameplay decisions to preserve

- **Badlands.** The approved routes should always offer a way forward. Preserve ramps, jumps, high lines and landings when refining the cliffs. Keep collision aligned with the visible rock. Use the [eight-tower combat scene](../scenes/test/badlands_combat_test.tscn) for a repeatable ride. The [region guide](../docs/biomes/badlands.md) describes its five regions. F5 can vary their order and length. See the [separate sandstone grip decision](../HANDOVER.md#sandstone-grip-is-on-hold).
- **Rider and camera.** Keep the authored boost pose. Check the right ankle on transitions, boots on the board and hands on the mast. [Rider motion](../scripts/player/glider_rider_motion.gd) runs before [leg IK](../scripts/player/glider_foot_ik.gd) and [grip correction](../scripts/player/glider_mast_grip.gd). The title idle intentionally frees a hand. Check [camera clearance](../scripts/player/glider_camera.gd) over crests for clipping and sudden snaps.
- **Combat.** [Flying debris](../scripts/player/glider_debris_deflector.gd) should bounce off without stopping the rider. [Spawn checks](../scripts/enemies/enemy_stream_spawner.gd) and [drone movement](../scripts/enemies/combat_drone.gd) use [formation clearance](../scripts/terrain/formation_clearance.gd) because a height sample alone can put an enemy inside a mesh. Look especially for laser drones in the campaign.
- **Performance.** Recheck towers 5–8 with simultaneous kills, chain reactions and overlapping impacts. The [late combat benchmark](../scripts/test/benchmark_late_combat.gd) uses rifle, Tesla, rockets and laser. Append `-- --sustained` for the longer run. Compare frame times and hitches at matched resolution, load and seed. The [streaming benchmark](../scripts/test/benchmark_badlands_streaming.gd) measures terrain CPU work separately.

## Audio and art direction

- The [menu theme carries into the run](../scripts/audio/gameplay_music.gd). Let it play through once. If it ends early, leave the music silent until E.O.N. pickup. Pickup starts the run score. Check both immediate and delayed pickup.
- Keep [Mars ambience](../scripts/audio/mars_ambience.gd) sparse with wind and drifting sand. Tower energy belongs to [tower audio](../scripts/audio/tower_audio.gd). Avoid rustling, constant rattles and sounds without a visible source.
- The [board](../scripts/audio/hoverboard_audio.gd) should hum electrically with a plasma thruster and a clear nitrous-like boost. Avoid combustion rumble, excessive hiss and a gunshot attack. The jump comes from the rigging catching air. Heavy landings combine electromagnetic cushioning with moving sand.
- Eve’s [crawler introduction](../scripts/audio/eve_dialogue.gd) belongs to level one. Leapers must never count as crawlers. Preserve the distinction between the introduction and later situational combat lines.
- For new SFX, the user has preferred ElevenLabs SFX v3 and an isolated preview followed by a mix in context. Check the current request for installation instructions. For human equipment, the visual references suggested rounded shells, graphite frames, pale panels, restrained red markings and small status displays. This remains a design direction. Follow the [surface resolution and filtering guide](../docs/texel-density.md).

## Verification

The three checks below passed during the visibility pass. The warning was also inspected at six canvas sizes from 640 × 360 through 3840 × 2160 and at 90%, 100% and 140% HUD scale. The fog check needs a graphics device. Headless Godot skips it.

Run from the project root in a fresh PowerShell session. The temporary data path isolates test settings from the player's saves.

```powershell
$godot = (Get-Command Godot_v4.7.2-stable_win64_console.exe).Source
$qa = New-Item -ItemType Directory -Force -Path '.godot\flight-checks'
$env:APPDATA = $qa.FullName
$env:LOCALAPPDATA = $qa.FullName
& $godot --headless --fixed-fps 60 --script res://scripts/player/verify_glider_headlights.gd
& $godot --headless --fixed-fps 60 --script res://scripts/world/verify_night_survival.gd
& $godot --windowed --resolution 1280x720 --fixed-fps 60 --script res://scripts/test/verify_mountain_fog.gd
```

For follow-up changes, choose the relevant checks for [route exits](../scripts/test/verify_badlands_passes.gd), [enemy clearance](../scripts/test/verify_badlands_enemy_clearance.gd), [debris](../scripts/player/verify_glider_debris.gd), [grip](../scripts/player/verify_glider_mast_grip.gd), [music](../scripts/audio/verify_gameplay_music.gd) or [dialogue](../scripts/audio/verify_eve_dialogue.gd).
