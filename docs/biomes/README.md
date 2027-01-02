# Biome playtests

Open a scene in Godot and press **F6**. Each biome starts with the loadout screen and offers **God Mode**. Use **1–8** to jump to a tower, **R** to retry the current leg, or **Esc → Restart Run** to change the loadout.

| Biome | Test scene | Reference |
| --- | --- | --- |
| Dunes | [dunes_combat_test.tscn](../../scenes/test/dunes_combat_test.tscn) | Press **V** while riding to cycle through Blended, Pure sand and Weathered at the same spot. |
| Badlands | [badlands_combat_test.tscn](../../scenes/test/badlands_combat_test.tscn) | Approved eight-tower course |
| Canyons | [canyons_combat_test.tscn](../../scenes/test/canyons_combat_test.tscn) | Approved eight-tower course and dune approach by default. Enable [Generate Route](canyons.md#procedural-playtest) for custom layouts |
| Salt Flats | [salt_flats_combat_test.tscn](../../scenes/test/salt_flats_combat_test.tscn) | Approved [eight-tower course](salt-flats.md#eight-tower-combat-test) |
| Fractured Wasteland | [fractured_combat_test.tscn](../../scenes/test/fractured_combat_test.tscn) | Eight-tower course in development · [Collapsed bridges](fractured-wasteland.md) |

## Across biomes

* Inspect the [twelve terraforming remnants](remnants.md) and rebuild their Blender parts and lighting.
* Press **F5** for the continuous campaign. See [world generation](world-generation.md) for the itinerary and transition shortcuts.
* Run the [route browser](../../scenes/test/procedural_world_test.tscn) with **F6** to choose a tower in a generated itinerary.
* Run the [transition tester](../../scenes/test/biome_transitions_test.tscn) with **F6** to compare all 20 directed biome crossings.
