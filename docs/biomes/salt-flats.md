# Salt Flats

A shallow lake dried up, leaving an open run across pale salt between the dunes. Two rusty channels lead back to the basin rim. The crust catches the low sun and shows the glider’s speed as the seams pass under the board. The real-world reference is [NASA’s view of cracked salt deposits on Mars](https://science.nasa.gov/photojournal/looking-for-salts-on-mars/).

## Eight-tower combat test

Open [salt_flats_combat_test.tscn](../../scenes/test/salt_flats_combat_test.tscn) and press **F6**. Pick a starter weapon or open **God Mode** to choose up to four weapons and set upgrade values. Tower jumps and retries keep the build. Use **Esc → Restart Run** to choose again.

The scene starts on the approach to Tower 1. **Page Up** goes back to the dunes for the full 14 km ride. Use **8**, then **T** to see the Dead Sea at golden hour. The combat test uses the first eight campaign distances, enemy schedules, upgrade shops and Sun Eater encounter. It runs separately from campaign progression.

| Towers | Region | What to look for |
| --- | --- | --- |
| 1–2 | Shoreline | Red sand gives way to cracked mud and windblown salt. |
| 3–4 | Mirror Flats | Shallow pools alternate with patches of dry crust. |
| 5–6 | Abandoned Waterworks | Look for gauge posts marking the approaches to three piers and three pump stations. |
| 7 | Salt Gardens | Winding channels run between raised shelves and clusters of salt spires. |
| 8 | Dead Sea | The last gauges lead into a broad, reflective lake with 270 m of open space around the boss spawn and a dry tower pad. |

| Key | Action |
| --- | --- |
| **1–8** / **R** | Skip to a tower approach / retry the current leg |
| **J** | Line up with the next ramp. Hold **W** to ride it. |
| **L** | Fill empty weapon slots |
| **T** | Cycle through day, golden hour and blue hour |
| **N** | Change the seed and start a fresh loadout at the same tower and lighting |
| **H** | Hide or show the test strip |

The [course generator](../../scripts/test/salt_flats_combat_plan.gd) uses the terrain seed for shorelines, channels, islands and jump placements. **N** cycles through 7241, 2873, 5419, 8632 and 9617. Set `TerrainManager.world_seed` in the inspector for a custom seed. Tower locations and the open central route stay fixed. The scene streams a 7 × 7 window of 256 m chunks and uses one reflection camera for the whole lake. Both courses share the same nearest-filtered surfaces, with 25.6 texels per metre on the ground and rock and 51.2 on the waterworks.

Run `godot --headless --fixed-fps 60 --script res://scripts/test/verify_salt_flats_combat.gd` for layout, ramp, enemy, retry, upgrade and completion checks. Append `-- --drive` to ride the full course with encounters and shops disabled and check streaming under the board.

## Three-tower showcase

Open [salt_flats_test.tscn](../../scenes/test/salt_flats_test.tscn) and press **F6**. The preview starts over shallow brine facing west. Press **L** once for golden hour, then **0** and hold **W** to ride from dry crust into a pool. The full route starts on the original dune ridge and runs about 2.29 km past three towers. The middle tower stands on a level patch in the salt. This scene runs independently of combat and campaign progression.

| Key | Action |
| --- | --- |
| **W** / **Shift** | Ride west / boost |
| **R** | Restart the full crossing from the dunes |
| **1–3** | Approach each tower |
| **4** | Enter from the cracked mud shore |
| **5** | Return to the shallow pool on the open pan |
| **6** | Follow the dry channel toward the bank |
| **7** | Pass the pumping station and the buried water main |
| **8** | Ride around an undercut salt island |
| **9** | Pass the broken pier |
| **0** | Start on dry crust just before a brine patch |
| **J** / **P** | Line up with the broken pier ramp / pump station ramp |
| **L** | Cycle through day, golden hour and blue hour |
| **C** / **H** | Change the camera distance / toggle the test display |

## Waterworks jumps

Press **J** for the tall pier jump or **P** for the lower crossing over the intake pipe. Hold **W** and follow the red edges. At speed, the board carries its climb into a glide where the ramp levels out. Hold **Shift** for a longer flight or tap **Space** at the cream markings near the lip for extra height. A slow approach lets you ride onto the deck.

The BR-07 pier and BR-02 pumping station use the original collision and hover profiles. Salt spray, chips and wake stop over the steel. You can still pass underneath the high part of the pier between the supports. Watch for the exposed pipe alongside it.

## Waterworks assets

The pier, pump and two gauge posts each use a single Blender assembly baked into an [ArrayMesh](../../resources/meshes/salt_flats) with two reduced levels of detail. Each origin sits at its surveyed position on the lake bed. The [ruins script](../../scripts/test/salt_flats_ruins.gd) builds the simplified collision shapes on the chunk worker. Re-exporting artwork does not add collision to bolts, rails, torn metal or cables.

All four meshes share the [salt deposits shader](../../shaders/test/salt_deposits.gdshader). Vertex color stores the original finish. UV selects markings from a 512 × 512 nearest-filtered stencil sheet covering 10 metres. Paint, markings and salt on machinery use the [prop density](../texel-density.md) of 51.2 texels per metre. Natural deposits use 25.6. UV2 holds metal content and baked ambient occlusion. The high-water datum stays level while the crust varies with surface orientation and material.

After editing a deck, run the course verification below. It samples the visible mesh at the centre and near both edges of the incline, crest and platform, then rides each jump and checks the pier underpass.

## Surface and terrain

The board follows the shallow washes and banks. Broad weathered plates give way to smaller cracks and smooth powder. Their rims affect shading alone, so crossing one at speed does not jolt the board. Pink, ivory and grey deposits break up the surface at distance. The shore, mineral outcrops, gauge posts and rusting waterworks share a high-water line 3.65 metres above the basin floor.

Brine collects in low spots between exposed salt rims. [One mirrored camera](../../scripts/test/brine_sky.gd) at 960 × 540 captures the live sky, Eve, the glider and all three towers. Eve and the sail share the rider’s animated skeletons. Towers use their distant silhouettes at every range. The camera samples the bed under the glider so the reflection stays on the water through jumps. Wind breaks up the image, exposed salt interrupts it and distant water fades to a damp sheen.

The reflection pass uses a shadowless copy of the sun and the current haze colour. Terrain, waterworks, exhaust and spray stay out of the capture. It switches off beyond the basin approach. For a quick check, press **5** to see Eve at rest, then **0** and hold **W** to see the sail and the middle tower in the next pool.

Clusters of crust fragments, buckled ridges and eroded salt islands leave a 64 m strip clear through the centre. Islands and banks each have two profiles. Overhangs vary around each layer and fallen slabs are part of the same mesh. Large formations and the main structures share the terrain collider. The smallest chips, railings and pipe collars are decorative. The distant dunes stay below the loaded basin through an optional material parameter. Ordinary streaming keeps its original horizon.

The glider and the terrain shader share the same moisture and crust maps. Skimming a pool raises mist, opens a short V-shaped wake and brings up a hiss on the Hoverboard bus. On dry ground the crust crunches, hard turns scatter chips and boosts sweep out a track that fades over 2.2 seconds. Jumping stops new spray and tracks. Switching checkpoints clears the wake and both sounds.

The sky clock holds the selected lighting while wind moves the clouds, shadows, low salt streamers, taller sheets and occasional dust devil. Powder collects on the sheltered sides of the waterworks. Reduced effects hide the sheets, streamers, dust devil, chips and heat shimmer, and halve the brine spray.

Salt Covered Mud (`wb2jfbalw`) and Dry Cracked Mud (`wkfjbcu`) use nearest sampling with mipmaps. Each 256 px tile covers 10 metres, matching the red sand's 25.6 texels per metre. The crust, nearest-filtered brine reflections and wake use that same ground grid. Airborne salt uses the existing sand particle spacing. The four packed resources ship with the scene. To regenerate them from the resized scans, run `godot --headless --script res://scripts/tools/bake_salt_flats.gd -- <resized-256-directory>`.

Run `godot --headless --fixed-fps 60 --script res://scripts/test/verify_salt_flats.gd` from the project root to check material scale, moisture across chunk seams, waterlines, landmark placement, wind, wake and sound transitions, lighting, collisions, both jumps and the full westbound ride. Use **F6** and **L** for the live reflection check, which requires a renderer.
