class_name WindStreaks
extends Node3D

## The moving window limits draw distance. Sand positions and heights stay
## anchored to the desert as the rider flies through it.
const SAND_SHADER := preload("res://shaders/airborne_sand.gdshader")
const DUST_SHADER := preload("res://shaders/wind_dust.gdshader")
const PLUME_SHADER := preload("res://shaders/crest_plumes.gdshader")
const SAND_NOISE := preload("res://assets/materials/vfx/sand_noise.tres")
const Density := preload("res://scripts/materials/texel_density.gd")
const STREAMS := 264
const EDDIES := 96
const PARTICLES_PER_EDDY := 32
const FIELD_WIDTH := 86.0
const FAR_WIDTH := 200.0
const FAR_STREAMS := 144
const DEFAULT_OPACITY := 0.70
# Leave room for the longest stream and its upwind samples on either side.
const GRID_SIZE := 64
const CELL_M := 2.0
const FAR_GRID_SIZE := 46
const FAR_CELL_M := 6.0
const MAX_LIT_SEGMENTS := 8 # Match wind_sand.gdshaderinc.
const LASER_LAYERS := [&"laser_primary_light", &"drone_laser_light", &"laser_bounce_light"]

@export var track_node_path: NodePath
## Match the rider's sampling grid in close shots with a narrow field of view.
@export var close_up := false
## Enable the broad streams, crest plumes and moving haze beyond the detailed field.
@export var distant_sand := true
@export_range(0.0, 1.0, 0.01) var crest_plume_opacity := 1.0
@export_range(0.0, 1.0, 0.01) var distant_haze_opacity := 1.0
## Scales all wind layers without changing how far the gusts lift the sand.
@export_range(0.0, 1.0, 0.01) var sand_opacity := DEFAULT_OPACITY

class DustProfile:
	var shape := Vector4.ONE # Stream length, width, lift and lateral curl.
	var tint := Vector3.ONE # Linear pigment multiplier.
	var density := Vector3.ONE # Airborne sand, crest plumes and horizon haze.


var _air := DustProfile.new()
var _ridge := DustProfile.new()
var _wind_field: WindField
var _track_node: Node3D
var _terrain: TerrainManager
@onready var _sand := MultiMeshInstance3D.new()
var _material := ShaderMaterial.new()
var _dust_material := ShaderMaterial.new()
var _far_material := ShaderMaterial.new()
@onready var _far_sand := MultiMeshInstance3D.new()
@onready var _plumes := MultiMeshInstance3D.new()
var _plume_material := ShaderMaterial.new()
var _crest_revision := -1
var _crest_center: Vector2i
var _drift := Vector3.ZERO
var _dust_sun := Vector4.ZERO
var _travel := 0.0
var _light_count := 0
var _light_origins := PackedVector4Array()
var _light_vectors := PackedVector4Array()
var _near := HeightWindow.new(GRID_SIZE, CELL_M)
var _far := HeightWindow.new(FAR_GRID_SIZE, FAR_CELL_M)


func _ready() -> void:
	top_level = true
	_light_origins.resize(MAX_LIT_SEGMENTS)
	_light_vectors.resize(MAX_LIT_SEGMENTS)
	if not track_node_path.is_empty():
		_track_node = get_node_or_null(track_node_path) as Node3D
	_material.shader = SAND_SHADER
	_material.set_shader_parameter("field_width", FIELD_WIDTH)
	_far_material.shader = SAND_SHADER
	_far_material.set_shader_parameter("field_width", FAR_WIDTH)
	_far_material.set_shader_parameter("distant", true)
	_far_material.set_shader_parameter("cell_m", FAR_CELL_M)
	_far_material.set_shader_parameter("ground", _far.texture)
	_dust_material.shader = DUST_SHADER
	for material in [_material, _dust_material]:
		material.set_shader_parameter("cell_m", CELL_M)
		material.set_shader_parameter("ground", _near.texture)

	# Segments let each stream bend with the slope instead of facing the camera.
	var strip := PlaneMesh.new()
	strip.subdivide_width = 11
	strip.subdivide_depth = 2
	_sand.name = "AirborneSand"
	_setup_batch(_sand, strip, _material, STREAMS, 1)
	add_child(_sand)

	var wide_strip := PlaneMesh.new()
	wide_strip.subdivide_width = 5
	_far_sand.name = "DistantSand"
	_setup_batch(_far_sand, wide_strip, _far_material, FAR_STREAMS, 1, FAR_WIDTH)
	_sand.add_child(_far_sand)
	_setup_plumes()
	# Stretching the 128px mip along even a nearby stream leaves 40 cm steps.
	# Use the full pattern at both distances, independently of the sand grid.
	for material in [_material, _dust_material, _far_material, _plume_material]:
		material.set_shader_parameter(&"sand_noise", SAND_NOISE)
		material.set_shader_parameter(&"full_resolution_noise", true)
	if close_up:
		for material in [_material, _dust_material, _plume_material]:
			material.set_shader_parameter(&"close_up_texels_per_m", Density.CHARACTER)

	# Dust and heavier grains travel together, then separate in each eddy.
	var dust := MultiMeshInstance3D.new()
	dust.name = "WindDust"
	_setup_batch(dust, QuadMesh.new(), _dust_material, EDDIES, PARTICLES_PER_EDDY)
	_sand.add_child(dust)
	_process(0.0)


func _setup_plumes() -> void:
	# Use world-space anchors even as the parent moves with the rider.
	var plume_strip := PlaneMesh.new()
	# Subdivide across the height too so bending a long plume doesn't
	# crease its wisps along a single diagonal from base to tip.
	plume_strip.subdivide_width = 19 if close_up else 15
	plume_strip.subdivide_depth = 3 if close_up else 1
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = plume_strip
	var side := (2 * TerrainManager.LOAD_RADIUS + 1) * ChunkBuilder.CRESTS_PER_SIDE
	batch.instance_count = side * side
	batch.visible_instance_count = 0
	_plume_material.shader = PLUME_SHADER
	_plumes.name = "CrestPlumes"
	_plumes.top_level = true
	# Slots are reassigned to different ridges during render updates.
	_plumes.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_plumes.multimesh = batch
	_plumes.material_override = _plume_material
	_plumes.extra_cull_margin = 115.0
	_plumes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_plumes.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_far_sand.add_child(_plumes)


func _setup_batch(batch: MultiMeshInstance3D, mesh: Mesh, material: ShaderMaterial,
		groups: int, group_size: int, width: float = FIELD_WIDTH) -> void:
	var field := MultiMesh.new()
	field.transform_format = MultiMesh.TRANSFORM_3D
	field.use_custom_data = true
	field.mesh = mesh
	field.instance_count = groups * group_size
	var extent := Vector3(width * 0.5 + 20.0, 90.0, width * 0.5 + 20.0)
	field.custom_aabb = AABB(-extent, extent * 2.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 390 + group_size + int(width - FIELD_WIDTH)
	for group in groups:
		var seed_data := Color(rng.randf(), rng.randf(), rng.randf(), 0.0)
		for particle in group_size:
			var index := group * group_size + particle
			seed_data.a = rng.randf()
			field.set_instance_transform(index, Transform3D.IDENTITY)
			field.set_instance_custom_data(index, seed_data)
	batch.multimesh = field
	batch.material_override = material
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	batch.gi_mode = GeometryInstance3D.GI_MODE_DISABLED


## The menu and standalone scenes retain the neutral dune profile.
func _dust_at(_x: float, _profile: DustProfile) -> void:
	pass


func _process(delta: float) -> void:
	if not is_instance_valid(_wind_field):
		_wind_field = get_tree().get_first_node_in_group("wind_field") as WindField
	if not is_instance_valid(_track_node):
		_track_node = get_tree().get_first_node_in_group("glider") as Node3D
	if not is_instance_valid(_terrain):
		_terrain = get_tree().get_first_node_in_group("terrain_manager") as TerrainManager
		_near.window = Rect2i()
		_far.window = Rect2i()
		_crest_revision = -1
		if _terrain != null:
			var origin := _terrain.run_origin
			var shelter := Vector3(origin.x, origin.y, 1.0 if _terrain.home_hangar else 0.0)
			for batch in [_material, _dust_material, _far_material]:
				batch.set_shader_parameter(&"hangar", shelter)
	if _track_node == null or _wind_field == null or _terrain == null:
		_sand.hide()
		_clear_haze()
		return

	global_position = _track_node.global_position
	var wind := _wind_field.get_wind_at(global_position)
	var speed := wind.length()
	var strength := smoothstep(0.0, 8.0, speed)
	_sand.visible = strength > 0.001
	if not _sand.visible:
		_clear_haze()
		if _light_count > 0:
			_update_laser_light(0.0)
		return

	var pos := Vector2(global_position.x, global_position.z)
	var old_shape := _air.shape
	var old_tint := _air.tint
	_dust_at(pos.x, _air)
	if old_shape != _air.shape or old_tint != _air.tint:
		for material in [_material, _dust_material, _far_material]:
			material.set_shader_parameter(&"wind_shape", _air.shape)
			material.set_shader_parameter(&"wind_tint", _air.tint)
	_near.update(_terrain, pos)
	_far_sand.visible = distant_sand
	if distant_sand:
		_far.update(_terrain, pos)
	# Integrate the wind vector so a change of direction bends existing paths.
	_drift += wind * delta
	_travel += speed * delta
	var direction := Vector2(wind.x, wind.z).normalized()
	_update_distant_wind(pos, direction, strength * sand_opacity if distant_sand else 0.0)
	_update_laser_light(strength)
	var sun := DayNightCycle.dust_sun(get_world_3d().environment)
	if sun != _dust_sun:
		_dust_sun = sun
		for material in [_material, _dust_material, _far_material, _plume_material]:
			material.set_shader_parameter(&"dust_sun", sun)
	for material in [_material, _dust_material, _far_material]:
		material.set_shader_parameter("drift", _drift)
		material.set_shader_parameter("travel", _travel)
		material.set_shader_parameter("wind_dir", direction)
		material.set_shader_parameter("strength", strength)
		material.set_shader_parameter("sand_opacity", sand_opacity * _air.density.x)


func displacement() -> Vector2:
	return Vector2(_drift.x, _drift.z)


func _clear_haze() -> void:
	if is_instance_valid(_terrain):
		_terrain.set_dust_flow(Vector3.ZERO)


func _exit_tree() -> void:
	_clear_haze()


func _update_distant_wind(pos: Vector2, direction: Vector2, opacity: float) -> void:
	_terrain.set_dust_flow(Vector3(_drift.x, _drift.z, opacity * distant_haze_opacity * _air.density.z))
	var plume_opacity := opacity * crest_plume_opacity
	_plumes.visible = plume_opacity > 0.0
	if not _plumes.visible:
		return
	_plume_material.set_shader_parameter(&"wind", Vector4(direction.x, direction.y, _travel, plume_opacity))

	# Reuse one batch. No terrain queries or transform uploads between chunk changes.
	var center := Vector2i((pos / TerrainManager.CHUNK_SIZE).floor())
	if _crest_revision == _terrain.crest_revision and center == _crest_center:
		return
	_crest_revision = _terrain.crest_revision
	_crest_center = center
	var count := 0
	for key in _terrain.dune_crests:
		var delta := (key - center).abs()
		if maxi(delta.x, delta.y) > TerrainManager.LOAD_RADIUS:
			continue
		for point in _terrain.dune_crests[key]:
			# The next biome's ridges are visible before the rider crosses.
			_dust_at(point.x, _ridge)
			_plumes.multimesh.set_instance_transform(count, Transform3D(Basis.IDENTITY, point))
			_plumes.multimesh.set_instance_color(count, Color(_ridge.tint.x, _ridge.tint.y, _ridge.tint.z, _ridge.density.y))
			_plumes.multimesh.set_instance_custom_data(count, Color(_ridge.shape.x, _ridge.shape.y, _ridge.shape.z, _ridge.shape.w))
			count += 1
	_plumes.multimesh.visible_instance_count = count


func _update_laser_light(strength := 1.0) -> void:
	# The glow quads already carry the exact start, direction and length of
	# each visible segment. Give primary beams priority over distant bounces.
	var count := 0
	for group in LASER_LAYERS:
		for node in get_tree().get_nodes_in_group(group):
			var strip := node as MeshInstance3D
			if not strip.is_visible_in_tree() or strip.get_world_3d() != get_world_3d():
				continue
			var hostile: bool = group == &"drone_laser_light"
			if hostile:
				strip.set_instance_shader_parameter(&"sand_flow",
					Vector3(_drift.x, _drift.z, strength * sand_opacity * _air.density.x))
			if count >= MAX_LIT_SEGMENTS:
				continue
			var line := strip.global_basis.y
			if line.length_squared() < 0.0001:
				continue
			var start := strip.global_position - line * 0.5
			var power: float = strip.get_instance_shader_parameter(&"power")
			_light_origins[count] = Vector4(start.x, start.y, start.z, 1.0 / line.length_squared())
			_light_vectors[count] = Vector4(line.x, line.y, line.z, -power if hostile else power)
			count += 1
	if count == 0 and _light_count == 0:
		return
	for material in [_material, _dust_material, _far_material]:
		if count > 0:
			material.set_shader_parameter(&"beam_origins", _light_origins)
			material.set_shader_parameter(&"beam_vectors", _light_vectors)
		if count != _light_count:
			material.set_shader_parameter(&"beam_count", count)
	_light_count = count


# A scrolling grid only samples newly exposed rows and columns. The
# coarse grid moves once for every three shifts of the near grid.
class HeightWindow:
	var grid_size: int
	var cell_m: float
	var window := Rect2i()
	var heights: Image
	var texture: ImageTexture

	func _init(size: int, step_m: float) -> void:
		grid_size = size
		cell_m = step_m
		heights = Image.create(size, size, false, Image.FORMAT_RF)
		texture = ImageTexture.create_from_image(heights)

	func update(terrain: TerrainManager, position_xz: Vector2) -> void:
		var size := Vector2i.ONE * grid_size
		var center := Vector2i((position_xz / cell_m).floor())
		var next := Rect2i(center - size / 2, size)
		if next == window:
			return
		var overlap := next.intersection(window)
		for z in range(next.position.y, next.end.y):
			var first := next.position.x
			var last := next.end.x
			if z >= overlap.position.y and z < overlap.end.y:
				if overlap.position.x == first:
					first = overlap.end.x
				else:
					last = overlap.position.x
			for x in range(first, last):
				var height := terrain.sample_height(x * cell_m, z * cell_m)
				heights.set_pixel(posmod(x, grid_size), posmod(z, grid_size), Color(height, 0, 0))
		window = next
		texture.update(heights)
