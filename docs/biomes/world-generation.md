# Westbound world generation

## Play the main campaign

Press **F5**, choose **Play** and launch a loadout. The campaign keeps the same glider, weapons, clock, enemies and upgrade flow while you ride across a boundary in either direction. You can ride past a tower without opening its menu. The terrain starts changing beyond the last tower's departure pad.

**Play**, **New Game** and **Restart Run** roll a fresh world seed in both editor and exported games. **Try Again** after death returns you to the hangar in the same world. The campaign remembers the last seed in `user://run_session.cfg` to avoid repeating the previous layout when you relaunch.

All 40 towers belong to two rotations of the five biomes. Dunes opens at the hangar. The four other biomes change order, and one or two pairs of visits exchange a tower. Across towers 1–16, Dunes, Badlands, Salt Flats and Fractures get 2–4 towers each and Canyons gets 3–5. Towers 17–40 bring each biome back for 3–6 towers in a new order. The first return differs from both Dunes and the biome at tower 16.

Godot’s **Output** panel lists the seed and tower ranges when the campaign loads. **Ctrl + 5** leads into the second rotation after tower 16.

During editor play, **Ctrl + 1–9** selects a boundary in travel order. The shortcut pauses briefly to load the destination, places you 192 m before the join and collects the E.O.N. if necessary. Hold **W** to ride through. Skipping clears nearby stream enemies and treats earlier bosses as defeated. It disables distance records and the end-of-run Vestige deposit for that run. Start a fresh run to play normally. Exported builds ignore these keys.

## Regional variation

Each visit rolls a regional order, relative lengths and one of three terrain variants. A return visit changes both the order and the variant. Each visit has a 25% chance to leave out one interior region. The remaining regions share its distance. Canyons and Fractures change regions only at complete section boundaries, so a short visit can fit fewer regions.

| Biome | What varies | Rare landmark |
| --- | --- | --- |
| Dunes | Wind direction across the ridges, swales, crescent crests and dune height | Buried impact ring |
| Badlands | Rust Spires, Pale Basin and Painted Steps between the Bluffs and Crown, with different relief | Twin buttes |
| Canyons | The Narrows, The Fracture and [The Spires](canyons.md#the-spires) shuffle between The Descent and The Abyss. The Spires opens the wash into a banked arc and a weaving shortcut between sandstone stacks. | Twin peaks on a rim |
| Salt Flats | Mirror Flats, Waterworks and Salt Gardens between Shoreline and Dead Sea, with different basin widths and channel bends | Broken ring of salt fins |
| Fractures | Spacing between crossings, the order of Uplift, Continental and Shattered, and the height of broken rock away from the routes | Curved ridge of rock fins |

Each visit has a 20% chance to place its landmark if that biome has not already had one. The normal terrain clearances still apply.

Every Dunes visit includes both weathered ground and stretches of pure sand. The seed places the drifts between the biome entrance and its last tower. Gravel, exposed bedrock and loose shale fade away at the edges. Both surfaces share the sand tint, ripples, wind and terrain height. In the [Dunes playtest](../../scenes/test/dunes_combat_test.tscn), press **V** while riding to compare the two surfaces in place. Return to **Blended** to follow the generated pattern.

Every campaign approach to a tower in Fractures has at least one crossing. Short approaches use fewer landings on each fork. Longer ones can fit several crossings with irregular combat platforms between them. Both the shelf and jump routes have ramps and open chasms. Falls remain lethal. The standalone eight-tower F6 course keeps its original layout.

## Light on the Dunes

When Godot streams a Dunes tile, a worker samples the terrain at 8 m and 24 m around each point on an 8 m grid. The bake records the slope, the shape of the crest or hollow and the regional sand colour. It uses four bytes per render vertex. The shader uses the current sun direction to warm exposed crests and cool sheltered slopes. This leaves the original sand textures, nearest filtering and texel density intact.

Eve, the glider and enemies sample the same grid and pick up a paler reflection over loose sand. The light fades at biome boundaries, disappears at night and falls to zero 16 m above the ground. The launch deck keeps its own lighting. Unloading a tile releases its grid.

Run `godot --headless --fixed-fps 60 --script res://scripts/test/verify_dune_lighting.gd` to check the mesh joins, surface change, rider and six enemy types. The campaign crossing test also checks that the terrain and moving models use the same bake on return visits.

## Distant terrain

The [Dunes and Badlands skyline](../../scripts/terrain/terrain_skyline.gd) follows the glider in 256 m by 1,024 m strips. Each strip samples its own biome's height field every 16 m and uses the same world-space material as the playable ground. The spacing controls geometry only. The sand and rock keep their normal texel density and nearest filtering.

The [terrain shader](../../shaders/test/terrain_skyline.gdshaderinc) overlaps the two surfaces before the detailed tiles unload. The skyline recedes into the existing backdrop by 1,120 m in the Dunes and 1,630 m in the Badlands. Keep those limits inside the strip cache and the inner transition inside the playable window, including the camera offset. Only the playable tiles provide collision, shadows and local lighting probes.

### Fog at biome crossings

The rider's location sets the haze for the whole view. The campaign clock applies daylight and local darkness once, then the terrain reads the current fog. The sky tint fades out near Fractured Wasteland crossings so the custom dust inside the fissures meets the neighbouring ground cleanly. Salt Flats reflections follow the same settings.

The Canyons and Fractured Wasteland mountains use scene fog at their actual distance. The [shared atmosphere shader](../../shaders/distant_atmosphere.gdshaderinc) carries the low sun's blue light across the distant dunes and both mountain ranges. The rock fades into the sky between 1,600 and 2,380 m. Writing `FOG` in a mountain shader replaces Godot's scene fog, even if the assignment is conditional.

## Compare crossings in F6

Open [Biome crossings](../../scenes/test/biome_transitions_test.tscn) and press **F6**. Choose a starting row and a destination. The 20 numbered rides cover both directions of each biome pairing. They use actual westbound campaign routes, so the opposite direction has its own approach terrain.

Each crossing shares a seeded ground profile across both terrain meshes. Sandstone, canyon gravel, salt crust and fractured basalt overlap in patches that follow the wind. Exposed sand uses the Dunes surface. Dust shifts directly between the two local profiles. A retry reproduces the same ground and material patterns.

Each ride starts 300 m before the boundary. Hold **W** to ride and use the usual steering controls. The distance indicator follows the glider across the boundary. You can turn back or ride deeper into the new biome.

| Key | Action |
| --- | --- |
| R | Return to the same approach |
| T | Cycle between noon, sunset and night |
| H | Hide or restore the review overlay |
| M or Esc | Choose another crossing |

The playtest keeps the sun angle fixed and leaves the wind running. Combat and tower menus stay off. It leaves the saved campaign seed and distance record alone. F5 keeps the normal loadout, enemies, clock and 192 m shortcuts.

## Edit the campaign

Open [campaign_biomes.tres](../../resources/campaign_biomes.tres) in the Inspector, or expand **GameWorld → TerrainManager → Biomes** in [game_world.tscn](../../scenes/game_world.tscn). Each **Itinerary** entry sets a biome, tower count and optional difficulty bias.

- With **Randomize Layout** on, the counts set the opening budget. Each opening visit can gain or lose one tower. Visits with one or two towers can only gain towers. The difficulty bias travels with the biome.
- With **Return Visits** on, the remaining towers fund a second visit for each entry. Leave at least one spare tower per entry or specify all 40 towers yourself.
- Turn both options off to use the exact order and counts in the list. Unassigned towers then use Dunes. The new seed still changes terrain within each stretch.

Keep the first stretch in Dunes for the hangar. An invalid itinerary falls back to Dunes. Campaign distances, boss numbers and the 40-tower finish come from the existing schedule.

[Campaign terrain](../../scripts/terrain/campaign_terrain.gd) streams both sides of a join in the same world. [CampaignBand](../../scripts/terrain/campaign_band.gd) chooses a whole chunk column beyond each departure pad and rebases the local generator without moving the tower. Use `terrain.region_at_x(world_x)` for physical terrain queries. A null result means campaign Dunes. Use `terrain.plan.for_tower(n)` for itinerary and progression.

## Browse standalone courses

Run [procedural_world_test.tscn](../../scenes/test/procedural_world_test.tscn) with **F6**. Select any tower to open the usual loadout screen, including God Mode. Red numbers mark boss encounters.

- **N** advances the seed and **Shift + N** restores the previous one. The Inspector's **World Seed** sets the starting value.
- Select the first tower of a row to start at that biome's entrance. Other buttons use its combat checkpoints. Fractured Wasteland starts you on the safe departure pad before a crossing.
- Finish the upgrade menu at the last tower of a row to continue. Both departure options load the next landscape. Weapons, upgrades, health and time of day carry across.
- **M** ends the playtest attempt and returns to the same map. Use **R** to retry locally, **L** to add weapons and **H** to hide hints.

The F6 scene uses the local combat tests, including their fixed lighting clock and checkpoint rules. Each change of biome loads a new scene. You cannot turn back into the previous landscape. F5, campaign saves and the standalone benchmark scenes keep their existing entry points.

## Set an F6 itinerary

Leave **Itinerary** empty to generate 7–9 stretches of 3–8 towers each. Dunes opens the route. Each biome appears once before the next cycle starts, and adjacent stretches differ. The generator budgets distance as well as tower count because the final tower legs are much longer.

For full control, add `BiomeStretch` resources to **Itinerary** in travel order. Set the biome and number of towers for each. Repeated biomes, one-tower visits and custom lengths above eight are allowed. An explicit recipe must cover all 40 towers. A seed change keeps this order and changes the procedural detail. The eight-tower benchmarks remain the visual references. Very short stretches can have fewer features.

## Shared generator

[world_generator.gd](../../scripts/game/world_generator.gd) uses [BiomeRoute](../../scripts/game/biome_route.gd) and the campaign's distance, difficulty and boss schedule. Generate once from the run seed and share the resulting plan as read-only data. Generation does not change the active `LevelRun` or read the session file.

```gdscript
const World := preload("res://scripts/game/world_generator.gd")

var plan := World.generate(world_seed, itinerary)
if plan == null:
    push_error("Invalid campaign itinerary")
    return
var visit := plan.at_world_x(player_x, origin_x)
var west_in_visit := origin_x - player_x - visit.origin_m
var nearby := plan.covering(chunk_min_x - margin, chunk_max_x + margin, origin_x)
```

Tower IDs start at 1. `plan.for_tower(n)` returns the visit containing the approach to that tower. Exactly at a boundary, `at_world_x` returns the departing leg's visit, matching `LevelLayout`. Coordinates east of home and west of the finish use the nearest visit. `covering` accepts either direction and returns visits in travel order.

Visit distances increase westward. The local tower coordinates in `visit.tower_offsets()` are negative X. Add `origin_x - visit.origin_m` to place them in campaign coordinates. Use `visit.seed_value` and each leg's seed for local layout decisions. Keep the campaign seed for progression.

## Campaign tower departures

The [departure planner](../../scripts/terrain/campaign_departures.gd) chooses the tower site and exit direction before the first chunks stream. Both upgrade menu choices return control 25 m from the tower, carrying the approach speed along that heading. The next 200 m give the player two seconds to steer at maximum boost. Use `terrain.tower_departure_direction(tower.global_position)` for the heading. The board and chase camera share it.

Numbered towers keep their scheduled X coordinates. Bonus towers keep their source level and reward roll. In Badlands and Canyons, the planner checks for a clear path through the wash and can move a bonus along its leg. Fractured Wasteland reserves dry ground between crossings or on the final landing. All five biomes check the centre line and both shoulders 12 m out. Steep sections get a local height profile shared by terrain workers and the glider.

## Regression checks

From the project root with Godot 4.7 on PATH, run

```text
godot --headless --script res://scripts/test/verify_world_generator.gd
godot --headless --fixed-fps 60 --script res://scripts/test/verify_procedural_world.gd
godot --headless --fixed-fps 60 --script res://scripts/test/verify_campaign_biomes.gd
godot --headless --fixed-fps 60 --script res://scripts/test/verify_campaign_runs.gd
godot --headless --fixed-fps 60 --script res://scripts/test/verify_tower_departures.gd
```

Run `godot --script res://scripts/test/verify_mountain_fog.gd` with a graphics device. The test isolates fog from rock lighting at 400, 800 and 1,500 m by day and night, then checks the daylight horizon at 2,400 m. To see the original sightline in F6, select **Fractured Wasteland** to **Canyons** and look about 40° to the side from the start.

The [departure test](../../scripts/test/verify_tower_departures.gd) samples every exit in the regression campaigns, then drives selected exits with the real glider and streamed collision. Append `-- 524849132` to compare numbered tower 22 with the bonus on the same leg. Bonus IDs in the log are 1000 plus the source level.

The generator checks 512 seeds for both campaign and standalone routes, including replay, regional variation, tower distances and boss clearances. The procedural world test exercises combat and transfers. The campaign tests drive over all nine joins and exercise the main menu, death, retry and restart buttons. Use an isolated Godot user data directory for the campaign tests.
