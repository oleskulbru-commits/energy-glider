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

## Three-tower regression course

[verify_salt_flats.gd](../../scripts/test/verify_salt_flats.gd) builds a shorter course in memory for automated checks. The route starts on the original dune ridge and runs about 2.29 km past three towers. The middle tower stands on a level patch in the salt.

## Waterworks jumps

In the eight-tower playtest, press **J** to cycle through the pier and pump station ramps. Hold **W** and follow the red edges. At speed, the board carries its climb into a glide where the ramp levels out. Hold **Shift** for a longer flight or tap **Space** at the cream markings near the lip for extra height. A slow approach lets you ride onto the deck.

The BR-07 pier and BR-02 pumping station use the original collision and hover profiles. Salt spray, chips and wake stop over the steel. You can still pass underneath the high part of the pier between the supports. Watch for the exposed pipe alongside it.

## Waterworks assets

The pier, pump and two gauge posts each use a single Blender assembly baked into an [ArrayMesh](../../resources/meshes/salt_flats) with two reduced levels of detail. Each origin sits at its surveyed position on the lake bed. The [ruins script](../../scripts/test/salt_flats_ruins.gd) builds the simplified collision shapes on the chunk worker. Re-exporting artwork does not add collision to bolts, rails, torn metal or cables.

All four meshes share the [salt deposits shader](../../shaders/test/salt_deposits.gdshader). Vertex color stores the original finish. UV selects markings from a 512 × 512 nearest-filtered stencil sheet covering 10 metres. Paint, markings and salt on machinery use the [prop density](../texel-density.md) of 51.2 texels per metre. Natural deposits use 25.6. UV2 holds metal content and baked ambient occlusion. The high-water datum stays level while the crust varies with surface orientation and material.

The pump station and broken pier carry two bounces of diffuse light in four bytes per vertex. Blender traces 144 rays per sample. The four channels in `CUSTOM0` record sky exposure and light from the bed directly below, to the left and to the right. The chunk worker samples the local water table once per site so a wet bank can tint the facing pipework blue. The sky clock colours the light and fades the salt bounce at dusk. Sun shadows still move across the deck.

The pump and pier each project one ground-only footprint at 25.6 texels per metre. The bake uses the height of the actual deck and pipes to soften the shade and gathers salt around buried supports. The projection fades between 90 and 150 metres. The smaller gauges use the directional lighting bake below and keep their existing painted finish.

After replacing either assembly, rebuild both bakes from the project root. Use the same scratch directory for each command. The final step updates the two mesh resources and their `_bed.res` footprints. An optional directory after the scratch path on the last command sends the output to an existing review folder.

```powershell
$bake = Join-Path $env:TEMP "waterworks-bake"
godot --headless --script res://scripts/tools/bake_waterworks.gd -- export $bake
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_waterworks.py -- $bake
godot --headless --script res://scripts/tools/bake_waterworks.gd -- pack $bake
```

After editing a deck, run the course verification below. It samples the visible mesh at the centre and near both edges of the incline, crest and platform, then rides each jump and checks the pier underpass.

## Light across the lake

Blender traces 192 rays per sample and two diffuse bounces for the nine natural deposit meshes and both depth gauges. Each vertex stores four square-root encoded bytes in `CUSTOM0` for the sky and three sectors of the lake bed. The bake captures shelter under overhangs and light exchanged between pieces of the same formation. The sun and its shadows still move with the clock.

The chunk worker rotates the sampling directions with the formation. Red sand returns terracotta light, cracked mud returns ochre and dry crust returns neutral light. Shallow brine shifts towards cyan and deeper pools return a softer blue. Small fragments use one nearby terrain sample. The larger formations project their baked sky cover into the spare `UV.y` of the ground grid. This gives them soft contact shade without adding decals or draw calls.

The ground, salt and steel use the same regional transitions, including shortened or reordered campaign visits. The Shoreline stays warm, the Mirror Flats pick up silver light, and the Waterworks mix cool steel shadows with warm reflected salt. Under the Salt Gardens shelves the shadows deepen towards blue-grey. The Dead Sea has a light blue fill beneath the existing reflection. The [shared lighting shader](../../shaders/test/salt_light.gdshaderinc) applies the fill to the diffuse surface only. No second sun, extra reflection camera or real-time GI is needed.

Eve, the glider, ground enemies and drones pick up the colour of the surface beneath them. The [chunk worker](../../scripts/test/salt_flats_light.gd) combines the [regional and mineral colours](../../scripts/world/waterworks_indirect.gd) with water depth and baked cover. It stores three bytes per ground vertex. Moving characters sample the same triangles the board rides on. Mixing the reflected colours directly avoids a white flash between sand and brine. Only the light interpolates across a triangle. The material textures keep their nearest filtering and texel density.

The bounce fades between 1 and 16 metres above the ground, at the edge of the basin and at dusk. It disappears with the terrain chunk. Changing character animations needs no rebake. The [combat check](../../scripts/test/verify_salt_flats_combat.gd) covers the rider, all six enemy types, height falloff and night. The [campaign check](../../scripts/test/verify_campaign_biomes.gd) covers the visit order and biome boundaries.

After changing natural formation geometry, its vertex order or either gauge, rebuild the [transfer resource](../../resources/meshes/salt_flats/lighting.res) and the two gauge meshes together. All distance levels index the same baked vertices.

```powershell
$bake = Join-Path $env:TEMP "salt-light"
godot --headless --script res://scripts/tools/bake_salt_light.gd -- export $bake
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_salt_light.py -- $bake
godot --headless --script res://scripts/tools/bake_salt_light.gd -- pack $bake
```

## Surface and terrain

The board follows the shallow washes and banks. Broad weathered plates give way to smaller cracks and smooth powder. Their rims affect shading alone, so crossing one at speed does not jolt the board. Pink, ivory and grey deposits break up the surface at distance. The shore, mineral outcrops, gauge posts and rusting waterworks share a high-water line 3.65 metres above the basin floor.

Brine collects in low spots between exposed salt rims. [One mirrored camera](../../scripts/test/brine_sky.gd) at 960 × 540 captures the live sky, Eve, the glider and all three towers. Eve and the sail share the rider’s animated skeletons. Towers use their distant silhouettes at every range. The camera samples the bed under the glider so the reflection stays on the water through jumps. Wind breaks up the image, exposed salt interrupts it and distant water fades to a damp sheen.

The reflection pass uses a shadowless copy of the sun and the current haze colour. It follows the active sky preset but omits the star field, which would turn into bright squares on the salt. The moons retain their night brightness. Terrain, waterworks, exhaust and spray stay out of the capture. It switches off beyond the basin approach. For a quick check, press **5** to see Eve at rest, then **0** and hold **W** to see the sail and the middle tower in the next pool.

Clusters of crust fragments, buckled ridges and eroded salt islands leave a 64 m strip clear through the centre. Islands and banks each have two profiles. Overhangs vary around each layer and fallen slabs are part of the same mesh. Large formations and the main structures share the terrain collider. The smallest chips, railings and pipe collars are decorative. The distant dunes stay below the loaded basin through an optional material parameter. Ordinary streaming keeps its original horizon.

The glider and the terrain shader share the same moisture and crust maps. Skimming a pool raises mist, opens a short V-shaped wake and brings up a hiss on the Hoverboard bus. On dry ground the crust crunches, hard turns scatter chips and boosts sweep out a track that fades over 2.2 seconds. Jumping stops new spray and tracks. Switching checkpoints clears the wake and both sounds.

The sky clock holds the selected lighting while wind moves the clouds, shadows, low salt streamers, taller sheets and occasional dust devil. Powder collects on the sheltered sides of the waterworks. Reduced effects hide the sheets, streamers, dust devil, chips and heat shimmer, and halve the brine spray.

Salt Covered Mud (`wb2jfbalw`) and Dry Cracked Mud (`wkfjbcu`) use nearest sampling with mipmaps. Each 256 px tile covers 10 metres, matching the red sand's 25.6 texels per metre. The crust, nearest-filtered brine reflections and wake use that same ground grid. Airborne salt uses the existing sand particle spacing. The four packed resources ship with the scene. To regenerate them from the resized scans, run `godot --headless --script res://scripts/tools/bake_salt_flats.gd -- <resized-256-directory>`.

Run `godot --headless --fixed-fps 60 --script res://scripts/test/verify_salt_flats.gd` from the project root to check material scale, moisture across chunk seams, waterlines, landmark placement, wind, wake and sound transitions, lighting, collisions, both jumps and the full westbound ride. Run the eight-tower scene with **F6**, then press **8** and **T** for the live reflection check, which requires a renderer.
