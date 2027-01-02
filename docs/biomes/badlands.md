# Badlands

## Eight-tower combat playtest

Open [badlands_combat_test.tscn](../../scenes/test/badlands_combat_test.tscn) and press **F6**. Pick a starter weapon or open **God Mode** to choose up to four weapons and set upgrade values. Use **Esc → Restart Run** to choose again.

Use **1–8** to start on the approach to a tower, **R** to retry, **L** to fill empty weapon slots, and **H** to toggle the controls and region name. Tower jumps and retries keep the build. The tower numbers below describe the test route. F5 launches the campaign, where region order and length follow the itinerary.

| Towers | Region | Landmarks |
| --- | --- | --- |
| 1–2 | Windward Bluffs | Long wind-carved fins with honey-coloured ribs and sand |
| 3–4 | Rust Spires | Iron-red pinnacles, narrow clefts and broken teeth above the high country |
| 5–6 | Pale Basin | Broad capstones on eroded pedestals, pale silt and a light mineral band low on the cliffs |
| 7 | Painted Steps | Tilted shelves with alternating cream sandstone and plum shale |
| 8 | Cinder Crown | Broken basalt columns and dark scree above patches of rusty sand |

## How the transitions work

[The course](../../scripts/test/badlands_combat_height.gd) locates the four boundaries between tower positions. Each boundary bends across the valley and blends over roughly 970 metres. The label switches at the midpoint. Sand and rock share [the same mineral transition](../../shaders/test/badlands_regions.gdshaderinc) in world coordinates, so it stays in place when the camera moves or a terrain chunk reloads.

[The scatter pass](../../scripts/test/badlands_mesa_scatter.gd) chooses one regional family per formation type and chunk, with some original outcrops left in each region. It runs after the route, ramp, cliff and sand deposits have been planned. Each replacement fits inside the existing footprint. If its feet cannot be buried or it fails the clearance check, the original formation remains.

Each set of [three Blender meshes](../../assets/3dmodels/world/badlands/regions/) has a rim, a skyline group and a low bench. Each mesh has two lower detail levels and a coarse shadow silhouette. Collision follows the detailed surface at every distance.

## Baked indirect lighting

The [lighting resource](../../resources/meshes/badlands/lighting.res) covers 58 meshes, the tucked shoulders of 15 walls and two repeating cliff profiles. Blender traces two diffuse bounces. The four vertex channels store square-root encoded sky, sand, low horizon and open hemisphere values. Reduced hulls take their lighting from the detailed surface. The bake retains the original UVs and the nearest-filtered rock and sand maps at 25.6 texels per metre.

The [ground and rock shaders](../../shaders/test/badlands_light.gdshaderinc) use the mineral transitions for reflected light. Windward Bluffs picks up gold, Rust Spires iron red, Pale Basin pale silt, Painted Steps sandstone and plum shale, and Cinder Crown subdued copper. The [clock](../../scripts/world/badlands_indirect.gd) colours that light at dawn and dusk. Blue hour keeps a cool sky fill and full night removes the daylight contribution.

During chunk construction, a worker places a 33 × 33 sky occlusion grid under each large formation using its transform and shoulder profile. On the ground, three vertex channels fade this shade with distance. The fourth byte is zero on sand and nonzero on fitted cliff profiles, which use the rock lighting instead. No extra lights, shadow maps or geometry are required.

In the campaign and the eight-tower combat scene, Eve and the glider share one sample beneath the board. Each crawler, charger, leaper and drone samples its own position. They use the same mineral palette, curved boundaries and visit order as the terrain. The [terrain sampler](../../scripts/test/badlands_combat_terrain.gd) reads the baked ground cover to soften the return near rocks and bring out plum in sheltered parts of Painted Steps. The light fades between 1 and 16 metres above the local ground, fades out at the biome boundary and switches off at night. The [enemy sampler](../../scripts/world/terrain_enemy_light.gd) shares finishes across the swarm and leaves drone lamps and exhaust alone.

Rebuild after changing the source meshes, UVs, shoulder shapes or profile order. Use the same temporary directory in all three commands, outside the game project.

```sh
godot --headless --script res://scripts/tools/bake_badlands_light.gd -- export ../badlands-bake
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_canyon_light.py -- ../badlands-bake badlands
godot --headless --script res://scripts/tools/bake_badlands_light.gd -- pack ../badlands-bake
```

## Checks

Run from the project root with a Godot 4.7 console executable.

```sh
godot --headless --fixed-fps 60 --script res://scripts/test/verify_badlands_combat.gd
godot --headless --fixed-fps 60 --script res://scripts/test/verify_campaign_biomes.gd
godot --headless --script res://scripts/materials/verify_texel_density.gd
godot --headless --script res://scripts/test/verify_badlands_passes.gd
godot --headless --max-fps 60 --script res://scripts/test/benchmark_badlands_streaming.gd
```

The combat check visits the eight checkpoints, validates the labels and rock families, compares collision triangles, and checks the encounter and retry flow. The pass check looks for a forward exit across five seeds and checks the escape routes below missed jumps. The streaming benchmark separates background construction from main-thread work.
