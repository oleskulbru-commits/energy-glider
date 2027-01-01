# Canyons

A dry river has cut through the high desert. From the board, the next bend fills the view. The player reads the sand at the foot of the cliffs, picks a bank and carries speed through the turn. The canyon opens around the tower long enough to see the next approach.

| | Badlands | Canyons |
| --- | --- | --- |
| Silhouette | Isolated mesas and arches against open sky | Tall, connected walls framing a strip of sky |
| Route choice | Climb a mesa, jump a gap or stay low | Take a broad outside bend or thread a shorter inside passage |
| Visual cue | Sandy slopes lead up to launch shelves | Pale sand continues around both sides of a rock fin. Dark rock marks the boundaries |
| Pacing | Climb, take off, land | Turn, commit, emerge into sunlight |

## Procedural playtest

Open [canyons_combat_test.tscn](../../scenes/test/canyons_combat_test.tscn) and press **F6**. **Generate Route** is on by default. The [route browser](../../scenes/test/procedural_world_test.tscn) also selects the generated layout automatically.

Pick a weapon or set up **God Mode**. The default seed is **7241**, starting at the descent with Towers 1–8 ahead. The lower panel shows the region, current terrain feature, seed, local tower number and route length. The mission at the top uses campaign tower numbers.

| Key | Action |
| --- | --- |
| **N** / **Shift+N** | Next / previous seed, keeping the current tower checkpoint |
| **T** | Cycle through 2, 4, 8 and 12 towers at the same seed, starting at the descent |
| **Page Up** / **Home** | Approach from the dunes / start of the descent |
| **End** / **Shift+End** | Leave the last tower facing west / look back at the exit from 1.12 km out |
| **Page Down** | Next region, wrapping to the descent |
| **J** / **Shift+J** | Start the next rock jump run / retry the current or most recent run |
| **V** | Cycle through elevation changes, taking the upper route at a rideable bridge |
| **B** | Jump to the next overhead formation, taking the covered line at a shortcut |
| **1–9**, **0** | Go to a local tower checkpoint. **0** goes to the tenth tower |
| **[** / **]** or **,** / **.** | Previous / next checkpoint, including towers beyond the tenth |
| **R** / **L** / **H** | Retry checkpoint / add weapons / hide or show hints |

Changing the seed or length rebuilds the scene and reopens the loadout. Checkpoint jumps keep the current build. A regular final tower completes the test on a visit. A final boss tower completes it when the boss is defeated.

### High routes and jumps

On **7241** with the default eight towers, press **J** to start 50 m before the first ramp. Follow the pale strip along the cliff as it bends back toward the wash. Keep the throttle down to glide off the lip. **Shift+J** retries the approach. The ramps in The Descent, The Fracture and The Abyss measure 102 m, 108 m and 105 m. Each climbs about 11 m above the bed and rises another 2.8 m at the lip. The low route stays open.

From **Home**, the third **V** takes the high approach to the crossing in The Narrows. For the same crossing from below, use **Home** and press **B** twice. Wait for each checkpoint to finish loading. The deck crosses a 67 m passage diagonally, 31 m above the wash with about 22 m of clear space underneath. The upper and lower routes rejoin before the tower.

Also try **5** for the tower overlook, then continue down into the next split. The plateau extends 225 m west of the tower centre. In The Spires, the outer bank rises up to 20 m above the inside shortcut. Elsewhere, look for 8–14 m channels in the wash and broad climbs that crest before long descents.

The campaign and the test share the [elevation profiles](../../scripts/test/canyons_grade.gd). Each layout fits features to the available space between turns, tower departures and boss approaches. Short visits can omit features. Ramp lengths vary from 96 to 120 m with the seed. In open basins, one bank curves inward to meet the jump. Both types of high route cut into the foot of the wall and share a clearance check with rock placement. The [crossing mesh](../../scripts/test/canyons_bridge.gd) supplies the second solid surface over the wash. The board selects it from above, and the landing ramps, terraces and rock jumps use the terrain collision grid.

The [rock placement pass](../../scripts/test/canyons_scatter.gd) fits smaller sandstone faces along the steep sides of the jumps, around the outer ends of the shelves and below both bridge approaches. Their angle follows the bank. The sand on the riding lines stays exposed. Each chunk owns the pieces centred inside it, so crossing a seam or returning to a checkpoint keeps the same rocks.

### Testing collisions

On seed **7241**, press **Home** and then **B** twice, waiting for the checkpoint to load each time. Skim a bank, then retry with a steeper approach. Sliding along the wall trails sparks and a scraping sound. Speed into the surface determines the impact sound, rider reaction, camera shake and deflection. Hard hits also throw sandstone chips. Steering stays available throughout. This pass leaves HP and enemy contact rules unchanged.

The [Canyons contact controller](../../scripts/player/canyon_contact.gd) adds clearance for the rider and leaves the sail free. Steep faces stop the hull while ramps continue to support the hover springs. On descent, a short ray beneath the centre lets the board settle onto raised rock. The deck and underside of the bridge retain their original triangles. Leaving the biome restores the previous physics material and disables the rider shape.

Each terrain worker combines the low sandstone faces into one collision shape per occupied tile. The shape follows the same transforms as the visible rock. The tall crowns, small chips and distant scenery have no extra shapes.

### The Spires

With **Generate Route** enabled, keep seed **7241**, first tower **1** and **8** towers. Pick a weapon, then press **Page Down** three times, letting each jump finish. The Spires starts at 8 km on this route. The original eight-tower course stays available with **Generate Route** off.

The cliffs recede and the wash splits around freestanding sandstone stacks. On this seed, take the pale sand to the left of the first stack to weave through three pairs of pillars. Take the broad bank to its right to hold boost through one long turn. The gaps between pairs let you change lines. After the next tower, the more widely spaced **Open gates** section gives you room to recover.

The campaign shuffles The Spires with The Narrows and The Fracture. A shorter visit can skip an interior region. The Descent opens the visit and The Abyss closes it when at least two sections fit. Boss approaches keep their vault and arena.

Each stack uses the terrain height field for collision. The [scatter pass](../../scripts/test/canyons_scatter.gd) layers fractured sandstone over the lower slopes, sets taller ribs back into the core and alternates split, overhanging and blade-shaped crowns. The chunk containing the pillar centre owns every piece. Each rotated mesh fits inside the pillar’s sloping apron, with the downhill edge of loose slabs sunk into the sand. These details reuse the wall meshes and baked lighting. The pale sediment follows both driving lines.

At a distance, each skyline strip batches simplified ribs and crowns for the pillars whose centres it contains. The distant pass uses the same seed and placements as the close rocks, skipping the rubble. The [skyline builder](../../scripts/test/canyons_combat_terrain.gd) samples the ground every 8 m around the feet and stitches those patches into the regular 16 m grid. Both layers use the existing distance fade. The skyline adds no collision or shadow casters.

The [spire bake](../../resources/meshes/canyons/spires.res) measures how much sky a short stack and a tall stack block above the sand. Each pillar scales these grids to its footprint and blends them by height relative to width. The sand, Eve, the glider and nearby enemies share that shade. The narrow gates receive less warm sandstone bounce than the open line. The sun still casts moving shadows.

### Leaving the canyon

The exit follows the last tower in the selected stretch. A long spur on the left and a recessed cliff on the right frame the ride out. Fallen blocks and fans of debris flank the sand. The transition returns fully to the surrounding dunes 944 m past the tower.

The [headland profile](../../scripts/test/canyons_headlands.gd) shapes both the playable terrain and a 16 m grid for each distant skyline. The two grids meet along a shared row on short stretches. The distant meshes have no collision. The streamed terrain supplies the collision surface and carries the detailed outcrops.

### Streaming through bends

The campaign keeps up to 5 × 5 detailed canyon tiles around the rider. Between the two headlands, workers build 1,024 m strips of the same seeded terrain on the 16 m grid. These strips carry the cliff silhouette and mineral bands without rock instances, shadows or collision.

Cliff pieces stay at full size and fade between 325 and 465 m from the camera. The distant grid is fully visible by 390 m, before the detailed grid fades out from 415 to 486 m. Both grids keep their heights as the camera moves. The background dunes stay below the wash across the full visit, including where the horizon mesh stretches outward. The far walls blend into the sky haze from 1,600 to 2,380 m.

To check the transition, look along a bend and ride across a 256 m tile boundary in both directions. The far rim and bridges should hold their shape as the nearby outcrops come into view. At sunset, look past a tower along a straight section and check for bright patches cutting across the floor.

### Sandstone bounce

The natural bridge, shortcut shelf, tilted slab and vault share [four baked profiles](../../resources/meshes/canyons/spans.res) across all visits. Blender traces each roof against a representative wash at 8 m elevation. The two mesh detail levels use the same per-vertex values for sky, west and east openings, and rock reflected light. The clock favours the eastern opening in the morning and the western opening in the evening. Blue hour keeps the sky contribution. At full night the extra light fades out.

The same resource holds two more profiles for the diagonal rideable bridge, one for each direction of the crossing. Blender traces 384 rays per vertex against the sloping banks and 512 per ground sample beneath the deck. At runtime the grid follows the bend of the wash. The underside and sides use the baked return. The deck shares the approach's sediment channels and cloud shadows. Its ends sit up to 6 cm inside the banks in the shader to avoid overlapping surfaces. Collision still uses the original level deck.

Terrain workers fit a 65 × 65 sky occlusion grid to each span and write the result into ground vertex alpha. Direct shadows still follow the sun. The scans retain nearest filtering with mipmaps and 25.6 texels per metre.

Eve and the glider sample the same baked shelter grid at the board each physics tick. Nearby banks bias the bounce toward the wall. Ground clearance weakens the return from the sand during jumps. In the campaign, the light shafts already projected onto the wash also brighten the passing rider. The skin shader applies this light to the finished fabric, hull, mast and sail using their world-facing normals. The original texture grids and nearest mip sampling stay intact. No extra shadow rays or render pass are needed.

Crawler, charger and leaper shells, drone hulls and their weapon housings use the same return. Each enemy samples at its own position, so two enemies on opposite sides of a bridge can have different lighting. Leapers and drones reuse the ground clearance from their flight paths. The sampler updates airborne targets every two physics ticks, nearby ground targets every four and those beyond 60 m every twelve. It adds up to twelve new enemies per tick to spread the setup cost when a large swarm enters the light.

The eight opaque finishes share the original nearest-filtered colour, normal and packed surface maps. Each mesh gets its own light value. Drone signals, exhaust and weapon effects keep their original materials. The sampler restores the original finishes at night and when leaving the Canyons. It stops processing outside the biome.

The [bank bake](../../resources/meshes/canyons/banks.res) covers 34 rock profiles and the loose stone mesh. Blender traces 256 rays per vertex and two diffuse bounces. Vertex data stores sky, sand, opposing sandstone and open hemisphere visibility. The clock colours those contributions as the sun moves. A ledge facing the sand picks up warmth while a recessed seam receives less light. Both mesh detail levels keep the same vertex data and original UVs.

Each large formation also has a 33 × 33 ground grid traced with 512 rays per sample. When a tile streams in, its worker fits those grids to the actual rock placements. Both contact shadows and light reflected off the wash follow the local elevation on climbs and descents. The grids fade into the continuous bank shading at tile boundaries. The combat route keeps the centre of both riding lines clear. Small pebbles receive light without casting individual ground patches.

Rebake after changing a roof profile, the bridge outline, the abutment shape or the representative dimensions. Changing a route seed or tower count reuses the existing bake. From the project root, use the same working directory outside the project for all three stages.

```sh
godot --headless --script res://scripts/tools/bake_canyon_light.gd -- export ../canyon-bake
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_canyon_light.py -- ../canyon-bake
godot --headless --script res://scripts/tools/bake_canyon_light.gd -- pack ../canyon-bake
godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyons_combat.gd
```

Rebuild the banks separately after changing a rock profile, its vertex order or its representative dimensions.

```sh
godot --headless --script res://scripts/tools/bake_canyon_light.gd -- export-banks ../canyon-bake
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_canyon_light.py -- ../canyon-bake banks
godot --headless --script res://scripts/tools/bake_canyon_light.gd -- pack-banks ../canyon-bake
godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyons.gd
```

Rebuild the spire grids separately if the core shape or height profiles change. The same grids work with any seed, tower count or region order.

```sh
godot --headless --script res://scripts/tools/bake_canyon_light.gd -- export-spires ../canyon-bake
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_canyon_light.py -- ../canyon-bake spires
godot --headless --script res://scripts/tools/bake_canyon_light.gd -- pack-spires ../canyon-bake
godot --headless --fixed-fps 60 --script res://scripts/test/verify_procedural_canyons.gd
```

### Designing a stretch

Select **SubViewport → Course → TerrainManager**. Set **World Seed**, then under **Procedural Route** choose **First Tower**, **Tower Count** and **Difficulty Bias**. Towers 1–8 cover 14 km. Towers 33–40 cover 49 km. A longer leg gets more turns, with space reserved for tower arrivals, departures and boss arenas.

For a custom order, add [BiomeStretch](../../scripts/game/biome_stretch.gd) resources to **Itinerary**. Each entry has a biome, a tower count and its own difficulty bias. For example, try Dunes × 3, Canyons × 4, Salt Flats × 5, Badlands × 9, Fractured Wasteland × 11 and Canyons × 8. Set **Canyon Visit** to **2** to play Towers 33–40. A valid itinerary overrides the standalone length and bias and disables **T**. An invalid itinerary or missing visit logs a warning and uses the standalone settings.

The [shared planner](../../scripts/game/biome_route.gd) assigns each stretch its neighbours, campaign distances, difficulty and reproducible seeds. It spaces out demanding turns, recovery sections and landmark reveals. The [Canyons generator](../../scripts/test/procedural_canyons_plan.gd) chooses the bends, divided channels, bowls, spires, bridges and vaults. Region boundaries follow section joins. The playtest uses the dune approach. The campaign uses the same generator with its own regional order and neighbouring biomes.

### Procedural regression checks

* `godot --headless --script res://scripts/test/verify_biome_route.gd` exercises mixed and repeated biomes, seed replay, all 820 contiguous tower ranges, route joins, clearances and sampled terrain.
* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyon_contacts.gd` checks scraping, deflection, head-on crashes, feedback, steering under boost, raised rock, both bridge surfaces and a generated sandstone face.
* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_procedural_canyons.gd -- --vertical` drives the glider across the upper deck and off each launch shelf on seed 7241, checking support, airtime and landings.
* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_tower_departures.gd` checks tower exits across the campaign and verifies that smoothing a bonus departure preserves takeoffs and bridge clearance.
* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_procedural_canyons.gd` checks the playable scene, streamed collisions, spire coverage and lane clearance, distant crowns and shoulders, skyline seams and triangle counts, region and tower jumps, both exit viewpoints, the exit skyline against the loaded terrain, regeneration, combat after Tower 8 and a late Canyons visit. Append `-- --drive` to steer both lines from the dune approach to Tower 8 with combat and visits disabled.
* Append `-- --vertical` to drive the three jumps and the high crossing. Both this and the default check verify that the sandstone clears the riding lines, its base stays buried and each piece appears once across chunk boundaries.

## Original eight-tower combat playtest

Open [canyons_combat_test.tscn](../../scenes/test/canyons_combat_test.tscn), select **SubViewport → Course → TerrainManager**, turn **Generate Route** off and press **F6**. Pick a starter weapon or open **God Mode** to choose up to four weapons and set upgrade values. Tower jumps and retries keep the build. Use **Esc → Restart Run** to choose again.

The playtest starts 320 m before Tower 1 with E.O.N. Press **Page Up** for the full approach from the dunes or **Home** for the descent into the first fork. The scene uses the first eight campaign tower positions, with Tower 8 at 14 km west of home. Playtest progress stays separate from the campaign.

From the dunes, look for the split crest on the left and the detached block below the recessed rim on the right. The entrance takes its cues from Valles Marineris. Branching gullies cut through layered plateaus and fallen slabs trail fans of rubble onto the sand. The central strip remains clear so the player can carry speed over the crest.

The [headland profile](../../scripts/test/canyons_headlands.gd) sets the main shapes and layers in world metres. Seeded noise chips the edges and varies surface detail. The same profile feeds both the 16 m distant mesh and the 4 m playable terrain. Only streamed terrain and formations have collision.

There are 12 forks. The approaches to Towers 1–4 each have one sweep and one fork. The longer approaches to Towers 5–8 each have two of each. The first two forks teach both sides. After that the broad bank can stay on the same side for two forks. Three bends have a second apex. Shallow channels and mineral streaks trace both lines, with sand piled at the walls and exposed rock on the outer banks. Each tower has a flat westbound exit.

| Towers | Region | What to try |
| --- | --- | --- |
| 1–2 | The Descent | Ride down from the dunes. Look for both routes 90 m before the first divider. |
| 3–4 | The Narrows | Pass under the first rock bridge, then try the covered inside cut on the way to Tower 4. The broad bank stays open to the sky. |
| 5–6 | The Fracture | Ride the long banks beneath tilted slabs and look for a second covered shortcut before Tower 6. |
| 7–8 | The Abyss | Follow the high walls around the final bend and through the 162 m rock passage. It opens into the Tower 8 amphitheatre, with 240 m of clear space around the boss spawn. |

Each of the seven overhead formations uses one shadow-casting mesh visible up to 2.5 km away. Its collision loads with the nearby terrain. The glider follows the wash underneath.

Like the Badlands combat playtest, the course holds daylight steady and uses the regular enemy progression, upgrade choices and death screen. To change the layout, edit **World Seed** on the scene's **TerrainManager** before running. Set **Start Tower** on **EonDirector** to open directly at a later checkpoint.

On Forward+, sunlight catches drifting dust at forks and tower approaches. The playtest uses direct sunlight through the rim. The campaign uses softer light reflected from a ledge. Both follow the sun angle and fade out in local darkness. On the default playtest layout, press **2** and look beside Tower 2 as you round the bend about 240 m out.

The [fog shader](../../shaders/test/canyons_sun_shafts.gdshader) splits each opening into three rays that share one terrain hit. Only the central ray reaches the sunlit patch on the sand. The project uses a volumetric fog size of 104 with 24 depth slices. This keeps the gaps visible after filtering at roughly the same cell count as the default size of 64 with 64 slices. When tuning the grid, check for flicker while riding through the light as well as separation from a distance.

| Key | Action |
| --- | --- |
| **Page Up** | Start in open dunes 1.12 km before the canyon entrance. |
| **Home** | Skip the approach and begin the descent. |
| **1–8** | Jump to a tower approach with the current loadout. **8** starts 770 m out, before the final bend. |
| **B** | Cycle through the seven rock passages. At a covered shortcut, start on the inside line. |
| **R** | Retry the current tower approach with full health. |
| **L** | Fill any empty weapon slots while keeping the equipped weapons. |
| **H** | Toggle the shortcut strip. |
| **Esc** | Pause. Restart from the pause menu to reset upgrades. |

## Three-tower regression course

[verify_canyons.gd](../../scripts/test/verify_canyons.gd) builds this shorter course in memory for automated checks.

The three towers use the Badlands test positions. The outer towers stay in the dunes. Each kilometre between towers has one sweeping turn and one fork. The wide channel changes sides between legs. Both routes rejoin before the next tower and can be flown without jumping or boosting.

* **Outside** — The 64–76 m channel has a sloping outer shoulder. Carry boost up the sand through the apex, then drop back towards the centre as the bank eases out.
* **Inside** — The shorter S-turn needs an earlier change of direction. The 34 m channel briefly narrows to 24 m on the first leg and 21 m on the second. Across the five test seeds the inside centreline saves roughly 45–62 m per fork. These are layout dimensions before weathering.

The wash opens up before the split and after the merge. The approach gives about 90 m to read the low tip of the divider. When a bend leads into the fork, a gentle descent and a cut in the near wall reveal the inside passage. The 240 m basin around the middle tower gives the rider room to line up for the second leg.

Three tiers of sandstone rise behind the outer banks. Along the central stretch, the rims reach roughly 410–640 m above the wash across the five test seeds. The lower ledges and the divider keep their original heights so riders can still see both entrances. The test scene holds the sun high enough to light parts of the floor between the shaded turns.

A split sandstone crown marks the first fork. Look for the collapsed wall around the broad sweep, the two tall fins framing Tower 2, and the overhang beside the narrow passage at the second fork. Their positions follow the channel as the seed changes.

The shelves and broken rims share the terrain's mineral streaks and pale bands. Fallen plates and scree sit in sand at the foot of the walls. The height grid supplies the main walls. Simplified shapes cover the exposed faces near the rider.

## Materials

The terrain, cliff meshes and loose rocks share the Badlands scans **Canyon Sandstone Rock** and **Layered Rock Cliff**. World coordinates keep the layers aligned across pieces. **Eroded Sandstone Cliff** picks out pale seams and exposed rims. **Rocky Sand** breaks up the banks while the driving lines keep their original ripples. The chunk builder stores the gravel mask in the blue vertex colour channel using the distance to the nearer bank.

The packed scans use nearest sampling with mipmaps at 25.6 texels per metre. The eroded cliff tile covers 10 × 5 m. The other three cover 10 × 10 m. The game loads the packed resources directly. To rebuild them from the resized Quixel library, run these commands from the project root.

```text
godot --headless --script res://scripts/tools/bake_badlands_sandstone.gd -- <resized-256-directory>
godot --headless --script res://scripts/tools/bake_canyons.gd -- <resized-256-directory>
```

## Verification

Run these checks from the project root.

* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyons_combat.gd` checks the plateau, gully, detached block, debris fans, fork visibility and arena on five seeds. It compares the distant skyline with the loaded triangles across the entrance. Other checks cover the approach outcrops, first fork, all seven roof clearances, open bypasses, all eight tower checkpoints, terrain seams, combat, retries, tower departures, the boss reward and cleanup. Run without `--headless` on Forward+ to check cliff size during fades, ground coverage, distant sand clearance, shaft direction and darkness.
* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyons_combat.gd -- --drive` steers from the Page Up checkpoint through all 12 forks twice, taking the inside line and then the outside line. It disables combat and visits for uninterrupted travel, checking ground clearance, collision availability and the number of loaded chunks.
* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyons.gd` checks the three-tower course, cliff heights and collisions, the shared scans, gravel placement, landmarks, bank clearances and sightlines. It also compares route lengths and steering, rides both lines at cruise speed and boosts through each outside bank.
