# Fractured Wasteland bridges and terrain lighting

Open [the short course](../../scenes/test/procedural_fractured_wasteland_test.tscn) in Godot with **F6**. Use **7**, **8**, **9** or **0** to start at a jump. Use **P** and **N** to change seeds. Look back across the gap after launch to see the exposed truss.

The short course, [eight-tower combat course](../../scenes/test/fractured_combat_test.tscn) and campaign share the same placement code. The old road ends in two yellow-edged tie plates. The fast route has a longer broken deck. The shelf route has a steeper collapse. If either support lacks a solid rim within 2.5 m, that crossing stays bare. A tie can be buried or absent on badly eroded ground.

The steel hangs below the takeoff. The original rock still supplies the lift, ground height and collisions. The spans retire with the cliff chunk. Individual spans have a 320 m visibility range and the short approach plates share one batch per chunk.

## Reading a jump

The eight-tower course and campaign add two amber bars on each side of a takeoff and one wide cyan band on each side of the receiving plate. The cyan pair sits farther back so it stays visible above the lip during descent. Each pair follows the actual cap triangles and can survive even if the truss is missing. No new lights or collision shapes are required.

At exposed sand edges the upper surface and wall share a chipped rim. This happens after copying the collision triangles, height grid and plume positions. The outermost grid vertices stay fixed, and the original 200 m cuts still govern a missed jump.

## Rebuilding the steel and its lighting

From the project root, use an empty scratch directory for Blender's editable scene, mesh exports and light coefficients.

```powershell
$bake = Join-Path $env:TEMP "fractured-spans"
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_fractured_spans.py -- $bake
godot --headless --script res://scripts/tools/bake_fractured_spans.gd -- $bake
```

The Blender script generates both spans and the tie plate. The Godot step packs them into `resources/meshes/fractured_wasteland/`. To test a rebake elsewhere, add a destination directory after `$bake` on the last line.

Each corner stores four square-root-encoded weights in `CUSTOM0`. For the spans these represent sky, near wall, opposite bank and deep fissure. The bake traces 144 rays per corner and two diffuse bounces against a representative cut. The tie plates use the flat ground solve. Sun direction and haze control the warm contribution at runtime. Direct shadows still follow the sun. The steel uses nearest sampling with mipmaps at 51.2 texels per metre, including on the tilted deck.

To rebuild the launch and landing markers, run these commands from the project root.

```powershell
$bake = Join-Path $env:TEMP "fractured-works"
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_fractured_works.py -- $bake
godot --headless --script res://scripts/tools/bake_fractured_spans.gd -- $bake res://resources/meshes/fractured_wasteland launch landing
```

The steel material reserves zero vertex alpha for the emissive glass on the gauges. Other coatings use a positive metallic fraction.

## Rebuilding the rock lighting

The procedural short course, combat course and campaign share `resources/meshes/fractured_wasteland/lighting.res`. Changing the route, seed or time of day reuses this resource. Rebuild it after changing debris topology, formation profiles or the plate cross section.

```powershell
$bake = Join-Path $env:TEMP "fractured-rocks"
New-Item -ItemType Directory -Force -Path $bake
godot --headless --script res://scripts/tools/bake_fractured_light.gd -- export $bake
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_fractured_light.py -- $bake
godot --headless --script res://scripts/tools/bake_fractured_light.gd -- pack $bake
```

Blender traces two diffuse bounces. Each repeated debris mesh carries its own sky, sand, bank and visibility weights in `CUSTOM0`. The generated surfaces use a smaller approximation.

- Six samples run from the exposed plate to the lower beds. The wall and its detached rocks measure depth from the same local lip. The light fades into cold shadow while horizontal views retain the haze in front of distant cliffs.
- Four example formations supply weights for exposed and recessed faces at the crown and foot. The fractional part of the basalt flag in V stores relative height. The shader recovers the flag before shading.
- Two 33 × 33 footprints shade the inner cap under a rock pile or a row of teeth. The terrain worker records this contact in unused negative U. The wall keeps its perimeter UVs in metres.

The sun and atmospheric colour drive the fill. No extra lights, lightmap textures or runtime ray casts are needed. The rock and sand scans retain nearest sampling with mipmaps at 25.6 texels per metre.

## Moving objects

Eve, the board, mast, sail, swarm shells and drone hulls and weapons use the plate, lip and recess samples from the same bake. Exposed plates return cool skylight. Near a break, the iron-rich wall adds a warmer reflection to downward-facing surfaces. Daylight, height above the surface and depth below the rim control its strength. The effect fades out at the edge of the biome and switches off at night.

Each terrain worker records exposed rim heights and proximity on an 8 m grid. A chunk registers its grid wherever the rock extends, including neighbouring chunks, and releases it on exit. Only this lighting estimate is interpolated. The materials keep their original maps, UVs, nearest filtering and texel density. The normal flight and enemy updates reuse existing ground probes. A teleport samples the destination separately because the old support plane can belong to a different slab.

## Verification

```powershell
godot --headless --fixed-fps 60 --script res://scripts/test/verify_procedural_fractured.gd
godot --headless --fixed-fps 60 --script res://scripts/test/verify_fractured_combat.gd
godot --headless --fixed-fps 60 --script res://scripts/test/verify_fractured_eight.gd
godot --headless --script res://scripts/test/verify_fractured_works.gd
godot --headless --fixed-fps 60 --script res://scripts/test/verify_campaign_biomes.gd
godot --headless --fixed-fps 60 --script res://scripts/player/verify_glider_sand.gd
godot --headless --script res://scripts/materials/verify_texel_density.gd
```
