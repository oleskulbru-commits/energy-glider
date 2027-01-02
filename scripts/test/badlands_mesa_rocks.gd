extends "res://scripts/test/badlands_rocks.gd"

## Blender meshes for the combat course. IDs match the scatterer's original
## families. Keep the six original slots so the footing pass can still use
## its two three-way style selections without changing the seeded layout.
const Cliffs := preload("res://scripts/test/badlands_cliff_rocks.gd")
const Lighting := preload("res://scripts/test/badlands_light.gd")
enum {
	SPLIT_RIM = Cliffs.FIRST + Cliffs.VARIANTS, PINNACLES, SHELF, BENCH, ROCKSLIDE, TALUS,
	SLIPPED_CROWN, WIND_SHELF, BROKEN_BUTTRESS, SPLIT_TERRACE,
	RECESSED_ALCOVE, UNDERCUT_SLAB, BEDDED_FIN, SLUMPING_LEDGE, WEATHERED_BENCH,
	FIRST_REGIONAL,
}
# One rim, one skyline group and one low formation per region, in route order.
const REGIONAL_SLOTS := [SPLIT_RIM, PINNACLES, BENCH]
const REGIONAL_FIT := 0.98
const RIMS := [Cliffs.FIRST, Cliffs.FIRST + 1, Cliffs.FIRST + 2,
		SLIPPED_CROWN, WIND_SHELF, BROKEN_BUTTRESS, SPLIT_TERRACE]
const FACES := [Cliffs.FIRST + 3, Cliffs.FIRST + 4, Cliffs.FIRST + 5,
		RECESSED_ALCOVE, UNDERCUT_SLAB, BEDDED_FIN, SLUMPING_LEDGE, WEATHERED_BENCH]
const MODELS: Array[ArrayMesh] = [
	preload("res://assets/3dmodels/world/badlands/stepped_bluff.res"),
	preload("res://assets/3dmodels/world/badlands/fault_twins.res"),
	preload("res://assets/3dmodels/world/badlands/inclined_beds.res"),
	preload("res://assets/3dmodels/world/badlands/fluted_bastion.res"),
	preload("res://assets/3dmodels/world/badlands/broken_block.res"),
	preload("res://assets/3dmodels/world/badlands/leaning_tooth.res"),
	preload("res://assets/3dmodels/world/badlands/lenticular_stone.res"),
	preload("res://assets/3dmodels/world/badlands/basalt_cleft.res"),
	preload("res://assets/3dmodels/world/badlands/lava_flake.res"),
	preload("res://assets/3dmodels/world/badlands/shear_slab.res"),
	preload("res://assets/3dmodels/world/badlands/tilted_plates.res"),
	preload("res://assets/3dmodels/world/badlands/fissure_stone.res"),
	preload("res://assets/3dmodels/world/badlands/upturned_shale.res"),
	preload("res://assets/3dmodels/world/badlands/hoodoo.res"),
	preload("res://assets/3dmodels/world/badlands/stacked_cairn.res"),
	preload("res://assets/3dmodels/world/badlands/twin_chimneys.res"),
	preload("res://assets/3dmodels/world/badlands/shale_trail.res"),
	preload("res://assets/3dmodels/world/badlands/basalt_scree.res"),
	preload("res://assets/3dmodels/world/badlands/debris_fan.res"),
	preload("res://assets/3dmodels/world/badlands/razorbacks.res"),
	preload("res://assets/3dmodels/world/badlands/serrated_fin.res"),
	preload("res://assets/3dmodels/world/badlands/wind_arch.res"),
	preload("res://assets/3dmodels/world/badlands/scalloped_rim.res"),
	preload("res://assets/3dmodels/world/badlands/flared_rim.res"),
	preload("res://assets/3dmodels/world/badlands/offset_rim.res"),
	preload("res://assets/3dmodels/world/badlands/fluted_wall.res"),
	preload("res://assets/3dmodels/world/badlands/stepped_wall.res"),
	preload("res://assets/3dmodels/world/badlands/fault_wall.res"),
	preload("res://assets/3dmodels/world/badlands/split_rim.res"),
	preload("res://assets/3dmodels/world/badlands/wind_cut_pinnacles.res"),
	preload("res://assets/3dmodels/world/badlands/broken_shelf.res"),
	preload("res://assets/3dmodels/world/badlands/low_bench.res"),
	preload("res://assets/3dmodels/world/badlands/slipped_beds.res"),
	preload("res://assets/3dmodels/world/badlands/talus.res"),
	preload("res://assets/3dmodels/world/badlands/slipped_crown.res"),
	preload("res://assets/3dmodels/world/badlands/wind_shelf.res"),
	preload("res://assets/3dmodels/world/badlands/broken_buttress.res"),
	preload("res://assets/3dmodels/world/badlands/split_terrace.res"),
	preload("res://assets/3dmodels/world/badlands/recessed_alcove.res"),
	preload("res://assets/3dmodels/world/badlands/undercut_slab.res"),
	preload("res://assets/3dmodels/world/badlands/bedded_fin.res"),
	preload("res://assets/3dmodels/world/badlands/slumping_ledge.res"),
	preload("res://assets/3dmodels/world/badlands/weathered_bench.res"),
	preload("res://assets/3dmodels/world/badlands/regions/wind_comb.res"),
	preload("res://assets/3dmodels/world/badlands/regions/leeward_fin.res"),
	preload("res://assets/3dmodels/world/badlands/regions/sand_ribs.res"),
	preload("res://assets/3dmodels/world/badlands/regions/red_needles.res"),
	preload("res://assets/3dmodels/world/badlands/regions/split_lancet.res"),
	preload("res://assets/3dmodels/world/badlands/regions/broken_teeth.res"),
	preload("res://assets/3dmodels/world/badlands/regions/table_stones.res"),
	preload("res://assets/3dmodels/world/badlands/regions/capstone_twins.res"),
	preload("res://assets/3dmodels/world/badlands/regions/mushroom_bed.res"),
	preload("res://assets/3dmodels/world/badlands/regions/painted_ledges.res"),
	preload("res://assets/3dmodels/world/badlands/regions/tilting_shelves.res"),
	preload("res://assets/3dmodels/world/badlands/regions/shale_cascade.res"),
	preload("res://assets/3dmodels/world/badlands/regions/basalt_crown.res"),
	preload("res://assets/3dmodels/world/badlands/regions/organ_cliffs.res"),
	preload("res://assets/3dmodels/world/badlands/regions/column_fall.res"),
]

# Only these placement data are shared with the terrain workers.
var footprints: Array[AABB] = []
var boxes: Dictionary[int, AABB] = {}
var roots: Dictionary[int, PackedVector3Array] = {}
var wall_depths: Dictionary[int, PackedFloat32Array] = {}
var loose_radius := PackedFloat32Array()
var shapes: Dictionary[int, ConcavePolygonShape3D] = {}


static func is_wall(id: int) -> bool:
	return id in RIMS or id in FACES


# Match the vertex selection in badlands_sandstone.gdshader, using the packed
# positions loaded by the renderer rather than reconstructing the fit.
static func wall_points(arrays: Array, profile: int) -> PackedVector3Array:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if profile:
		# Packed arrays are shared. Each pose must start from the original wall.
		points = points.duplicate()
		var folded: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		for i in points.size():
			var point := points[i]
			if profile & (1 if point.x < 0.0 else 2):
				points[i] = Vector3(point.x, folded[i].x, folded[i].y)
	return points


func _init(bake: Lighting = null) -> void:
	loose_radius.resize(ARCH)
	for id in MODELS.size():
		var model := MODELS[id]
		_meshes[id] = bake.lit_mesh(model, id) if bake else model.duplicate() as ArrayMesh
		_register(id, model)
	footprints.make_read_only()
	boxes.make_read_only()
	roots.make_read_only()
	wall_depths.make_read_only()


func _register(id: int, mesh: ArrayMesh) -> void:
	var box := mesh.get_aabb()
	boxes[id] = box
	# Shallow chips stay below the board. Never turn them into obstacles.
	if id == TALUS or (id >= RUBBLE and id < FIN):
		return
	if is_wall(id):
		wall_depths[id] = mesh.get_meta("wall_depths")
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for profile in (4 if is_wall(id) else 1):
		_build_collision(id + profile * MODELS.size(), wall_points(arrays, profile),
				arrays[Mesh.ARRAY_INDEX], mesh.get_meta("shadow_indices"), is_wall(id))

	if id < ARCH:
		# A tilted top can extend past the old 7 m / 18 m setback.
		# Match the slope limits applied by the scatterer's _seat.
		var tilt := 0.10 if is_large(id) else 0.48
		for point in points:
			var reach := Vector2(point.x, point.z).length() + tilt * absf(point.y)
			loose_radius[id] = maxf(loose_radius[id], reach)
	elif id >= Cliffs.FIRST:
		if id < SPLIT_RIM:
			footprints.append(box)
		# The lower skirt of a wall is level. Fractured shelves have
		# multiple feet at different heights. Ignore unused LOD vertices.
		var below := box.position.y * (0.94 if is_wall(id) else 0.5)
		var foot := PackedVector3Array()
		var seen := PackedByteArray()
		seen.resize(points.size())
		for index: int in arrays[Mesh.ARRAY_INDEX]:
			if not seen[index] and points[index].y <= below:
				foot.append(points[index])
				seen[index] = 1
		roots[id] = foot


func _build_collision(id: int, points: PackedVector3Array, indices: PackedInt32Array,
		silhouette: PackedInt32Array, wall: bool) -> void:
	var outline := PackedVector3Array()
	for index in silhouette:
		outline.append(points[index])
	if wall:
		# Coarse triangles span the joints. Recess the caster just inside
		# the face to keep triangular shadows off sunlit stone.
		Cliffs._inset_shadow(outline)
	_shadows[id] = outline

	# Build the triangle tree once, from the visible near surface. Neither
	# camera LOD changes nor coarse shadow outlines modify the physics.
	# Mesh.get_faces() rounds local coordinates before nonuniform scaling.
	var faces := PackedVector3Array()
	faces.resize(indices.size())
	for i in indices.size():
		faces[i] = points[indices[i]]
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shapes[id] = shape


func mesh_for(id: int, material: Material) -> ArrayMesh:
	var mesh := _meshes[id]
	if mesh.surface_get_material(0) != material:
		mesh.surface_set_material(0, material)
	return mesh
