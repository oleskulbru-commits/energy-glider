# Lighting for upgrade towers, bonus towers and Solis

The game ships six baked meshes in `resources/meshes/upgrade_tower/`. The three
hulls share their geometry between regular and bonus sites. The service bays,
radar dish and distant radar silhouette keep the same visibility ranges and
index buffers. The moving sun, floodlights, beacon and warning lamps remain
live. Solis has a separate set of meshes in `resources/meshes/home_tower/`.

## How the light works

Blender traces 144 cosine-weighted directions at each distinct receiving corner
and gathers two diffuse bounces. Sky access, sand bounce, warm window spill and
cyan equipment spill occupy the four channels of an RGBA8 vertex attribute.
The shared hull and bays store separate results in CUSTOM0 and CUSTOM1 for the
regular and bonus assemblies. Each radar mesh only needs its own CUSTOM0.
The vertex shaders square the encoded weights before interpolation.

The ground is a diffuse plane at the tower base. A sheltered centre and weaker
contribution at grazing angles approximate the sand around the footings. This
keeps the bake reusable on procedural terrain. Individual dunes, nearby props
and the variable-length underground piers are outside the bake.

Each viewport's day/night clock drives three shared materials and, when
Solis is present, one extra finish for the hangar shell. Adjust the
sky, sand and lamp strengths in [tower_indirect.gd](../scripts/world/tower_indirect.gd).
The [hull shader](../shaders/tower_hull.gdshader) keeps the original steel and
solar PBR maps and samples them with nearest mipmaps. The packer scales only
the middle-distance solar UVs to match the [25.6 texels/m exterior tier](texel-density.md).

## Ground colour by site

When a tower snaps to the terrain, it samples its own
site, even if the player is far away and the terrain meshes have yet to
load. The campaign translates the site to the current visit's coordinates.
The three hull distances, service bays and both radar meshes receive one
instance parameter, `tower_ground`. RGB holds the linear ground tint and
alpha blends it with the original red sand. The shared clock scales the
ground contribution down to zero at night. Sky access and lamps keep their
own baked weights.

- Dunes use the local mix of red and pale sand.
- Badlands use the mineral colours of the surrounding region.
- Canyons use sandstone, with less light under spans and near the Spires.
- Fractured Wasteland uses the basalt shelf colour with dust on the approach.
- Salt Flats sample eight directions at 19 and 82 metres. This includes
  brine beyond the dry foundation. Relays in the surrounding dunes retain
  more warm sand, and the brine camera copies each tower's tint to its
  reflected hull and dish.

Changing these colours reuses the existing vertex bake, textures and UVs.
Run `verify_campaign_biomes.gd`, `verify_salt_flats.gd` and
`verify_salt_flats_combat.gd` in `scripts/test` to check placement,
reflections and the Dead Sea across seeds.

## Ground contact and sand

The base and four footplates project two shared contact maps onto the ground
layer at 25.6 texels/m. The map for the circular base covers 25 m. Each foot
uses the same 12.5 m map in the prevailing wind direction. They fade between
90 and 150 m. Sun shadows and floodlights remain dynamic.

At placement, the tower samples eight heights around the shaft and four per
foot. One shared mesh uses those heights to follow the terrain. The drifts
use the Dunes sand surface and settle into the terrain between 60 and 96 m.
They add no collision. The hull and bay shaders use the same sand scan on
low metal, leaving the signs, lamps and Solis interior alone.

Rebuild the two contact maps and the drift mesh after changing the footing
dimensions, the prevailing wind or the sand scan. Run these commands from
the project root with the imported textures available.

```powershell
godot --headless --path . --script res://scripts/tools/bake_tower_contacts.gd
godot --headless --path . --script res://scripts/world/verify_outpost_spawner.gd
godot --headless --path . --script res://scripts/world/verify_tower_lighting.gd
godot --headless --path . --script res://scripts/materials/verify_texel_density.gd
```

## Rebuild after a mesh change

Use an imported project, Godot 4.7 and Blender with NumPy. Run the commands
from the project root with a fresh scratch directory outside the project.
The first step exports the three imported GLB hulls and the existing relay
and radar meshes in Godot vertex order. It ignores any prior light attributes.
Keep these inputs unchanged until the pack step completes.

```powershell
$bake = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
godot --headless --path . --script res://scripts/tools/bake_tower_light.gd -- export $bake
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_tower_light.py -- $bake regular
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_tower_light.py -- $bake bonus
godot --headless --path . --script res://scripts/tools/bake_tower_light.gd -- pack $bake
godot --headless --path . --script res://scripts/world/verify_tower_lighting.gd
godot --headless --path . --script res://scripts/materials/verify_texel_density.gd
```

The packer replaces the attribute stream in Godot's serialized ArrayMesh
surfaces, preserving the original encoded normals and tangents. Check this
layout after upgrading Godot. If the GLB surface order or panel proportions
change, recheck the steel and solar slots and the authored solar density in
the packer. Inspect the gallery and radar from below at midday, dusk and
midnight, then check the hull transitions around 225 m and 650 m.

## Solis exterior

The Solis bake uses the trimmed hulls, their 25° mounting angle and the
bunker in place of the regular service bays. Each hull and the relay carry
their own exterior light in CUSTOM0. The shared bunker and hangar mesh
keeps its existing interior and gate light in CUSTOM0 and stores the
exterior in CUSTOM1. The apron keeps its gate spill. The deck wear and
51.2 texels/m interior stay on the shell material. The outward-facing
panels and tower use the 25.6 texels/m world grid.

The bake also projects the assembled base from below. One 45 m contact
map covers the four angled feet, walls and ramp. It uses the same terrain
mask, density and distance fade as the other towers. The contact has no
direction, so the moving sun and the floodlights can cast their own shadows.

After replacing the Solis meshes, pack the interior first. Then use a fresh
directory for the exterior to keep the two tower assemblies separate.

```powershell
$solis = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
godot --headless --path . --script res://scripts/tools/bake_tower_light.gd -- export-solis $solis
blender --background --factory-startup --python-exit-code 1 --python scripts/tools/bake_tower_light.py -- $solis solis
godot --headless --path . --script res://scripts/tools/bake_tower_light.gd -- pack-solis $solis
godot --headless --fixed-fps 60 --path . --script res://scripts/world/verify_home_hangar.gd
godot --headless --path . --script res://scripts/world/verify_tower_lighting.gd
godot --headless --path . --script res://scripts/materials/verify_texel_density.gd
```
