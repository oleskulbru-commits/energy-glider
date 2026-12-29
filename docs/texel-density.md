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
- For drone guns, laser cannons, missiles and the crawler and charger shell, the [enemy atlas bake](../scripts/tools/enemy_atlas.gd) balances individual UV islands. Keep at least 80% of the surface within the same tolerance, or 95% for missiles. Missile fins need two-dimensional coverage on every face.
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
godot --headless --script res://scripts/tools/bake_alien_shells.gd
godot --headless --script res://scripts/tools/bake_drone_finishes.gd
```

The two enemy bakes write both the meshes in `resources/meshes/enemies` and matching materials in `assets/materials/enemies`. Keep these outputs together. Append `-- --uv-only` to each command to skip the leaper, drone hull and launcher housing. The crawler bake also remaps the fractured shell. The drone bake covers all six rack positions and both flying missile sizes. Run the density check again after either bake.
