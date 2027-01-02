# Surface texel density

Use the following targets at the object's normal gameplay scale. One Godot unit is one metre.

| Surface | Texels per metre | Width of a 256 px tile |
| --- | ---: | ---: |
| Terrain, rock, tower exteriors and the E.O.N ground crust | 25.6 | 10 m |
| Equipment, hangar interiors, waterworks and the E.O.N mineral | 51.2 | 5 m |
| Eve, enemies and weapons | 102.4 | 2.5 m |

The playable glider, its rig, the service board and the jacket keep their authored finishes. UI, sky, particles and projected warnings have their own grids. A ground warning texel covers two terrain texels along each axis.

## Authoring

- For repeating maps, divide the target density by the texture dimensions to get UV repeats per metre. A 192 px cliff tile repeats every 7.5 m. A 256 × 128 canyon tile repeats every 10 × 5 m.
- For painted atlases, measure the area-weighted median density after applying skin binds and object transforms. If coverage is uniform, keep UV placement intact and scale the atlas width by target density divided by measured density. Keep the median within 15% of the tier.
- The Rebel drones share a 1792 × 1536 atlas. Their Blender UVs target 102.4 texels per metre. For drone guns, laser cannons and crawler and charger shells, keep at least 80% of the surface within the same tolerance. Missiles need 95% coverage and two-dimensional UVs on every face.
- Use nearest sampling for all visible surface maps. Use nearest with mipmaps for surfaces that recede into the distance. Match colour, normal, roughness and metallic grids. Eve's face stores extra samples at hair and skin boundaries to prevent bleeding across UV islands. The colour grid is 48 × 48.
- Keep [material constants](../scripts/materials/texel_density.gd) and [shader constants](../shaders/texel_density.gdshaderinc) together when tuning the world scale.

## Rendering

The live title and gameplay use **Native · TAA** by default. **Light sharpening** in Graphics restores local contrast after temporal anti-aliasing. It samples one render pixel in each direction and caps the correction at about six levels per 8-bit channel. The HUD and menu controls draw afterwards. Native · Unfiltered and the scaled presets skip this pass.

The five biomes share nearest mipmap sampling for dune sand and its normal map. The 128 px base tile still covers 5 metres. Use the original UV scale for each mip level.

## Verification

Run `godot --headless --script res://scripts/materials/verify_texel_density.gd` to measure the loaded models. Run the same command without `--headless` to check shader compilation on a graphics device. The individual biome tests also check the loaded terrain materials.

Run `godot --script res://scripts/ui/verify_options.gd` with a graphics device to check the sharpening radius and HUD edges at 4K.

After re-exporting a model, update its reference measurement and run the corresponding offline bake. The game loads shared materials directly.

```sh
godot --headless --script res://scripts/tools/bake_glider_head.gd
godot --headless --script res://scripts/tools/bake_menu_head.gd
godot --headless --script res://scripts/tools/bake_alien_shells.gd
godot --headless --script res://scripts/tools/bake_drone_finishes.gd
```

Run both head bakes in order. The first prepares the riding atlas from `head.res`. The second bakes the hairline and facial planes into `menu_head.res` and builds `menu_wisps.res`. Gameplay and the menu share these two meshes and the same wind masks. Keep the source head's vertex order intact.

The two enemy bakes write both the meshes in `resources/meshes/enemies` and matching materials in `assets/materials/enemies`. Keep these outputs together. Append `-- --uv-only` to each command to skip the leaper, legacy drone hull and launcher housing. The crawler bake also remaps the fractured shell. The original drone bake still supplies both flying missile sizes and legacy meshes.

For the active missile, laser and MG skins, open `Rebel-Drones/Rebel Drones.blend` in the art workspace and run its embedded `export_fleet.py`. From the game project, run `godot --headless --script /path/to/Rebel-Drones/bake_fleet.gd`. The exporter creates three distance meshes for each hull and weapon. The bake aligns them with the existing sockets. The six racked missiles use the original drone bake.

Keep `resources/meshes/enemies/rebel/`, `assets/materials/enemies/rebel_fleet.res` and `shaders/drone_mechanisms.gdshader` together. Only the armour surface uses the texture atlas. The final surface carries part IDs and offsets for the moving mechanisms. Run the density check, `scripts/materials/verify_smooth_normals.gd` and `scripts/enemies/verify_combat_drones.gd` after baking. The alternate EARTH fleet and its Godot snapshot are stored separately in the art workspace under `Earth-Drones/`.
