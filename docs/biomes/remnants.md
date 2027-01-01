# Terraforming remnants

Run [Terraforming Preview](../../scenes/test/terraforming_preview.tscn) with F6.
Use **1–4** for the biome, **V** for the variant and **Space** for camera angles.
The [campaign planner](../../scripts/world/terraforming_sites.gd) uses the same four builders.

| Site | Variants | Blender parts |
| --- | --- | --- |
| Badlands | Ruptured biosphere, exposed frame, sunken dome | Pressure lock and arch, footing anchor, cistern, three roof extractors |
| Fractures | Water main, heat exchanger, cable vault | Portal and cheek, clamp, torn jackets, flanges, radiator, cable hood |
| Canyons | Breached dam, reservoir intake, dry spillway | Control room, access shaft, gallery, haunch, intake crown and ribs, spillway piers, arch, throat and rubble |
| Salt Flats | Evaporation ponds, brine channels, crusted reservoir | Gantry variants, geared pump, sluice footing, scupper, wall shoe and coping |

The biosphere entrance carries the large **EDEN** wordmark with **BIOSPHERE COMPLEX** beneath it. The civil works, vaults and gates use smaller versions of the same emblem and lettering. Mount the back of each plaque against its parent panel, with local +Z pointing out. Keep the functional markings visible and the canyon intakes unnumbered.

## Building the models

Run from the project root in Blender 5.3 and Godot 4.7. The Python source builds editable meshes in `.godot/remnant_bake/Remnants.blend` and an intermediate binary. Copy that file elsewhere before regenerating if you edited the meshes by hand.

```sh
blender -b --factory-startup --python-exit-code 1 -P scripts/tools/model_remnants.py
godot --headless --script scripts/tools/pack_remnants.gd
```

To use an edited workshop instead, replace the first command with
`blender -b --factory-startup your-workshop.blend --python-exit-code 1 -P scripts/tools/model_remnants.py -- export`.
The exporter reads the **00  Fabrication   /   Blender modules** scene when present. Other scenes in the review file are assembled examples. Only the local mesh coordinates in the fabrication scene go into the kit. Apply rotation and scale before exporting. Keep socket origins, object names, the **Metres** UV layer and the material **finish** values. Material viewport colours supply the base tints.

Each UV unit covers a metre. [Texel density](../texel-density.md) and nearest sampling are shared with the rest of the world. The Blender exporter splits shading at 30° and stores short-range occlusion in the second UV channel alongside the material identifier. The site bake supplies broader sky visibility and bounce. Sunlight and shadows still follow the game clock. Complete the export with a light bake and verify the result.

```sh
godot --headless --script scripts/tools/bake_remnant_light.gd -- export
blender -b --factory-startup --python-exit-code 1 -P scripts/tools/bake_remnant_light.py
godot --headless --script scripts/tools/bake_remnant_light.gd -- pack
godot --headless --script scripts/test/verify_remnant_density.gd
godot --headless --fixed-fps 60 --script scripts/test/verify_terraforming.gd
```

Keep `resources/meshes/terraforming/fittings.res` together with the twelve light fields in the same folder. Workers append rigidly transformed modules to the original material batches. Keep decorative fittings outside the ranges captured by `solid_from`. Contact shapes still use the simple civil engineering profiles.

## Grounding

Sample the bed in site coordinates, including when a casting is rotated. For a local gate socket, first transform its position into the site, sample there, then bring the foot back to the gate. Salt deposits and sand banks use the same ground triangles as the player. All drifts on a site share one sparse surface, with a submerged outer row and ground lighting at the join. For the salt flats, `brine_rims` places two mineral bands at the same heights on the steel gates and the concrete. The exposed utility ends remain attached to separate fracture plates and do not provide support across the gap.
