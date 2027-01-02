# Terraforming remnants

Run [Terraforming Preview](../../scenes/test/terraforming_preview.tscn) with F6.
Use **1–4** for the biome, **V** for the variant and **Space** for camera angles.
Press **R** to vary the damage and weathering on the same ground. Hold the right mouse button and use **WASD** and **Q/E** to inspect a fitting.
The [campaign planner](../../scripts/world/terraforming_sites.gd) uses the same four builders.

| Site | Variants | Blender parts |
| --- | --- | --- |
| Badlands | Ruptured biosphere, exposed frame, sunken dome | Pressure lock, arch, footing anchor, cistern, roof extractors, hanging irrigation gallery and manifold |
| Fractures | Water main, heat exchanger, cable vault | Portal and cheek, clamp, torn jackets, flanges, radiator, cable hood, lift hoist and broken gallery |
| Canyons | Breached dam, reservoir intake, dry spillway | Control room, access shaft, hinged gallery, haunch, intake crown and ribs, spillway piers, arch, throat and fallen crest |
| Salt Flats | Evaporation ponds, brine channels, crusted reservoir | Gantries, pump, sluice footing, scupper, wall shoe, coping, switchhouse, torn pipe and halite |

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
godot --headless --fixed-fps 60 --script scripts/test/verify_salt_flats.gd
```

Keep `resources/meshes/terraforming/fittings.res` together with the twelve light fields in the same folder. Workers append rigidly transformed modules to the original material batches. Keep decorative fittings outside the ranges captured by `solid_from`. Contact shapes still use the simple civil engineering profiles.

## Grounding

Sample the bed in site coordinates, including when a casting is rotated. For a local gate socket, first transform its position into the site, sample there, then bring the foot back to the gate. Salt deposits and sand banks use the same ground triangles as the player. All drifts on a site share one sparse surface, with a submerged outer row and ground lighting at the join. For the salt flats, `brine_rims` places two mineral bands at the same heights on the steel gates and the concrete. The exposed utility ends remain attached to separate fracture plates and do not provide support across the gap.

In the Canyons, `waterline` is relative to the site's bed frame. The terrain converts it to a world height while the site is resident. The two mineral bands continue onto nearby rock upstream and fade on the downstream side. Keep their profile in `old_shore.gdshaderinc` shared by stone, concrete and steel.

In the Salt Flats, the mineral batch stores pond fill in `UV2.x` as `3 + 0.36 × fill`. The second component measures distance to the bank. Vertex alpha controls the exposed deposit. Wet areas sample the same reflection viewport and wind as the main brine surface. Exclude the thin deposit from the probe bake. Only the large, continuous pipes support the glider.

## Wind and wear

The site seed determines the wear on paint and glass. The sky visibility bake distinguishes exposed paint from sheltered joints. In opaque salvage meshes, vertex alpha encodes cable stiffness. Leave both cable collars and every rigid part at 1.

Record damaged fittings in `failures` in site coordinates. Within 94 m of the camera, wind can shake loose dust and small chips at the closest fitting. One spatial sound on the Ambience bus plays there. Reduced motion suppresses the cable movement and particles. The sound and debris have no collision bodies.
