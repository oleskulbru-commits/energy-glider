# Canyons

A dry river has cut through the high desert. From the board, the next bend fills the view. The player reads the sand at the foot of the cliffs, picks a bank and carries speed through the turn. The canyon opens around the tower long enough to see the next approach.

| | Badlands | Canyons |
| --- | --- | --- |
| Silhouette | Isolated mesas and arches against open sky | Tall, connected walls framing a strip of sky |
| Route choice | Climb a mesa, jump a gap or stay low | Take a broad outside bend or thread a shorter inside passage |
| Visual cue | Sandy slopes lead up to launch shelves | Pale sand continues around both sides of a rock fin. Dark rock marks the boundaries |
| Pacing | Climb, take off, land | Turn, commit, emerge into sunlight |

## Procedural playtest

Open [procedural_canyons_test.tscn](../../scenes/test/procedural_canyons_test.tscn) and press **F6**. Pick a weapon or set up **God Mode**. The default seed is **7241**, starting at the descent with Towers 1–8 ahead. The lower panel shows the region, current terrain feature, seed, local tower number and route length. The mission at the top uses campaign tower numbers.

| Key | Action |
| --- | --- |
| **N** / **Shift+N** | Next / previous seed, keeping the current tower checkpoint |
| **T** | Cycle through 2, 4, 8 and 12 towers at the same seed, starting at the descent |
| **Page Up** / **Home** | Approach from the dunes / start of the descent |
| **End** / **Shift+End** | Leave the last tower facing west / look back at the exit from 1.12 km out |
| **Page Down** | Next region, wrapping to the descent |
| **B** | Jump to the next overhead formation, taking the covered line at a shortcut |
| **1–9**, **0** | Go to a local tower checkpoint. **0** goes to the tenth tower |
| **[** / **]** or **,** / **.** | Previous / next checkpoint, including towers beyond the tenth |
| **R** / **L** / **H** | Retry checkpoint / add weapons / hide or show hints |

Changing the seed or length rebuilds the scene and reopens the loadout. Checkpoint jumps keep the current build. A regular final tower completes the test on a visit. A final boss tower completes it when the boss is defeated.

### Leaving the canyon

The exit follows the last tower in the selected stretch. A long spur on the left and a recessed cliff on the right frame the ride out. Fallen blocks and fans of debris flank the sand. The transition returns fully to the surrounding dunes 944 m past the tower.

The [headland profile](../../scripts/test/canyons_headlands.gd) shapes both the playable terrain and a 16 m grid for each distant skyline. The two grids meet along a shared row on short stretches. The distant meshes have no collision. The streamed terrain supplies the collision surface and carries the detailed outcrops.

### Designing a stretch

Select **SubViewport → Course → TerrainManager**. Set **World Seed**, then under **Procedural Route** choose **First Tower**, **Tower Count** and **Difficulty Bias**. Towers 1–8 cover 14 km. Towers 33–40 cover 49 km. A longer leg gets more turns, with space reserved for tower arrivals, departures and boss arenas.

For a custom order, add [BiomeStretch](../../scripts/game/biome_stretch.gd) resources to **Itinerary**. Each entry has a biome, a tower count and its own difficulty bias. For example, try Dunes × 3, Canyons × 4, Salt Flats × 5, Badlands × 9, Fractured Wasteland × 11 and Canyons × 8. Set **Canyon Visit** to **2** to play Towers 33–40. A valid itinerary overrides the standalone length and bias and disables **T**. An invalid itinerary or missing visit logs a warning and uses the standalone settings.

The [shared planner](../../scripts/game/biome_route.gd) assigns each stretch its neighbours, campaign distances, difficulty and reproducible seeds. It spaces out demanding turns, recovery sections and landmark reveals. The [Canyons generator](../../scripts/test/procedural_canyons_plan.gd) chooses the actual bends, divided channels, bowls, bridges and vaults. Region boundaries follow section joins. Short stretches can skip intermediate regions. The playtest renders the selected Canyons stretch with the existing dune approach. The other four biome generators and the F5 campaign remain separate.

### Procedural regression checks

* `godot --headless --script res://scripts/test/verify_biome_route.gd` exercises mixed and repeated biomes, seed replay, all 820 contiguous tower ranges, route joins, clearances and sampled terrain.
* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_procedural_canyons.gd` checks the playable scene, streamed collisions, region and tower jumps, both exit viewpoints, the exit skyline against the loaded terrain, regeneration, combat after Tower 8 and a late Canyons visit. Append `-- --drive` to steer both lines from the dune approach to Tower 8 with combat and visits disabled.

## Original eight-tower combat playtest

Open [canyons_combat_test.tscn](../../scenes/test/canyons_combat_test.tscn) in Godot and press **F6**. Pick a starter weapon or open **God Mode** to choose up to four weapons and set upgrade values. Tower jumps and retries keep the build. Use **Esc → Restart Run** to choose again.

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

All seven overhead formations stream with the terrain, cast shadows and have collision. The glider follows the wash underneath.

Like the Badlands combat playtest, the course holds daylight steady and uses the regular enemy progression, upgrade choices and death screen. To change the layout, edit **World Seed** on the scene's **TerrainManager** before running. Set **Start Tower** on **EonDirector** to open directly at a later checkpoint.

On Forward+, sunlight catches drifting dust at forks and tower approaches when the sun clears the rim. The shafts follow the sun angle and fade out in local darkness. To see one on the default layout, press **2** and ride toward Tower 2. Look beside the tower as you round the bend about 240 m out.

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

## Three-tower preview

The three towers use the Badlands test positions. The outer towers stay in the dunes. Each kilometre between towers has one sweeping turn and one fork. The wide channel changes sides between legs. Both routes rejoin before the next tower and can be flown without jumping or boosting.

* **Outside** — The 64–76 m channel has a sloping outer shoulder. Carry boost up the sand through the apex, then drop back towards the centre as the bank eases out.
* **Inside** — The shorter S-turn needs an earlier change of direction. The 34 m channel briefly narrows to 24 m on the first leg and 21 m on the second. Across the five test seeds the inside centreline saves roughly 45–62 m per fork. These are layout dimensions before weathering.

The wash opens up before the split and after the merge. The approach gives about 90 m to read the low tip of the divider. When a bend leads into the fork, a gentle descent and a cut in the near wall reveal the inside passage. The 240 m basin around the middle tower gives the rider room to line up for the second leg.

Three tiers of sandstone rise behind the outer banks. Along the central stretch, the rims reach roughly 410–640 m above the wash across the five test seeds. The lower ledges and the divider keep their original heights so riders can still see both entrances. The test scene holds the sun high enough to light parts of the floor between the shaded turns.

A split sandstone crown marks the first fork. Look for the collapsed wall around the broad sweep, the two tall fins framing Tower 2, and the overhang beside the narrow passage at the second fork. Their positions follow the channel as the seed changes.

The shelves and broken rims share the terrain's mineral streaks and pale bands. Fallen plates and scree sit in sand at the foot of the walls. These meshes are decorative and stay outside the riding lines. The underlying terrain still handles wall collisions.

Open [canyons_test.tscn](../../scenes/test/canyons_test.tscn) in Godot and press **F6**. The preview starts facing both entrances to the first fork with combat on. Crawlers emerge in pairs, backed by a charger or a leaper. New packs appear as you travel west. The glider carries an automatic two-round burst rifle.

| Key | Action |
| --- | --- |
| **F** | Switch enemies on or off during flight. This clears the encounter and restores health. |
| **V** | Toggle the cliff meshes, landmarks, debris, eroded bands and gravel together. The setting carries over when switching seeds. |
| **T** | Retry the current checkpoint with full health, including after a death. |
| **R** | Start the full crossing from the dunes. |
| **1–3** | Approach a tower. |
| **4 / 5** | Ride the outside bank / inside cut at the first fork. |
| **6 / 7** | Ride the outside bank / inside cut at the second fork. |
| **M** | Pause the fight and view the routes. Press again to resume. |
| **P/N** | Cycle seeds and keep the current combat setting. |

## Materials

The terrain, cliff meshes and loose rocks share the Badlands scans **Canyon Sandstone Rock** and **Layered Rock Cliff**. World coordinates keep the layers aligned across pieces. **Eroded Sandstone Cliff** picks out pale seams and exposed rims. **Rocky Sand** breaks up the banks while the driving lines keep their original ripples. The chunk builder stores the gravel mask in the blue vertex colour channel using the distance to the nearer bank.

The packed scans use nearest sampling with mipmaps at 25.6 texels per metre. The eroded cliff tile covers 10 × 5 m. The other three cover 10 × 10 m. The game loads the packed resources directly. To rebuild them from the resized Quixel library, run these commands from the project root.

```text
godot --headless --script res://scripts/tools/bake_badlands_sandstone.gd -- <resized-256-directory>
godot --headless --script res://scripts/tools/bake_canyons.gd -- <resized-256-directory>
```

## Verification

Run these checks from the project root.

* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyons_combat.gd` checks the plateau, gully, detached block, debris fans, fork visibility and arena on five seeds. It compares the distant skyline with the loaded triangles across the entrance. Other checks cover the approach outcrops, first fork, all seven roof clearances, open bypasses, all eight tower checkpoints, terrain seams, combat, retries, tower departures, the boss reward and cleanup. Run without `--headless` on Forward+ to check shaft direction and darkness too.
* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyons_combat.gd -- --drive` steers from the Page Up checkpoint through all 12 forks twice, taking the inside line and then the outside line. It disables combat and visits for uninterrupted travel, checking ground clearance, collision availability and the number of loaded chunks.
* `godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyons.gd` checks the three-tower preview, cliff heights and collisions, the shared scans, gravel placement, landmarks, bank clearances and sightlines. It also compares route lengths and steering, rides both lines at cruise speed and boosts through each outside bank.
