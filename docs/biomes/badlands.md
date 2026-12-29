# Badlands

## Eight-tower combat playtest

Open [badlands_combat_test.tscn](../../scenes/test/badlands_combat_test.tscn) and press **F6**. Pick a starter weapon or open **God Mode** to choose up to four weapons and set upgrade values. Use **Esc → Restart Run** to choose again.

Use **1–8** to start on the approach to a tower, **R** to retry, **L** to fill empty weapon slots, and **H** to toggle the controls and region name. Tower jumps and retries keep the build. These regions belong to the combat test scene. F5 still launches the campaign.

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

## Checks

Run from the project root with a Godot 4.7 console executable.

```sh
godot --headless --fixed-fps 60 --script res://scripts/test/verify_badlands_combat.gd
godot --headless --script res://scripts/test/verify_badlands_passes.gd
godot --headless --max-fps 60 --script res://scripts/test/benchmark_badlands_streaming.gd
```

The combat check visits the eight checkpoints, validates the labels and rock families, compares collision triangles, and checks the encounter and retry flow. The pass check looks for a forward exit across five seeds and checks the escape routes below missed jumps. The streaming benchmark separates background construction from main-thread work.
