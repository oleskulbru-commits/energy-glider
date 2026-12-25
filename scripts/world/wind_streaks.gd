class_name WindStreaks
extends Node3D

## The moving window limits draw distance. Sand positions and heights stay
## anchored to the desert as the rider flies through it.
const SAND_SHADER := preload("res://shaders/airborne_sand.gdshader")
const DUST_SHADER := preload("res://shaders/wind_dust.gdshader")
const PLUME_SHADER := preload("res://shaders/crest_plumes.gdshader")
const SAND_NOISE := preload("res://assets/materials/vfx/sand_noise.tres")
const STREAMS := 264
const EDDIES := 96
const PARTICLES_PER_EDDY := 32
const FIELD_WIDTH := 86.0
const FAR_WIDTH := 200.0
const FAR_STREAMS := 144
# Leave room for the longest stream and its upwind samples on either side.
const GRID_SIZE := 64
const CELL_M := 2.0
const FAR_GRID_SIZE := 46
const FAR_CELL_M := 6.0
const MAX_LIT_SEGMENTS := 8 # Match wind_sand.gdshaderinc.
const LASER_LAYERS := [&"laser_primary_light", &"drone_laser_light", &"laser_bounce_light"]

@export var track_node_path: NodePath
## Enable the broad streams, crest plumes and moving haze beyond the detailed field.
@export var distant_sand := true
@export_range(0.0, 1.0, 0.01) var crest_plume_opacity := 1.0
@export_range(0.0, 1.0, 0.01) var distant_haze_opacity := 1.0
## Scales all wind layers without changing how far the gusts lift the sand.
@export_range(0.0, 1.0, 0.01) var sand_opacity := 0.70

var _wind_field: WindField
var storm_direction := Vector3.RIGHT
var storm_alignment := 0.0
var storm_boost := 0.0
var storm_surge := 0.0
var _track_node: Node3D
var _terrain: TerrainManager
@onready var _sand := MultiMeshInstance3D.new()
var _material := ShaderMaterial.new()
var _dust_material := ShaderMaterial.new()
var _far_material := ShaderMaterial.new()
var _spiral_material := ShaderMaterial.new()
var _spirals := MultiMeshInstance3D.new()
@onready var _far_sand := MultiMeshInstance3D.new()
@onready var _plumes := MultiMeshInstance3D.new()
var _plume_material := ShaderMaterial.new()
var _crest_revision := -1
var _crest_center: Vector2i
var _drift := Vector3.ZERO
var _travel := 0.0
const MAX_STORMS := 8
const MAX_TUNNELS := 8
const LANES := 12
var _tunnel_lines := PackedVector4Array()
var _tunnel_shapes := PackedVector4Array()
var _tunnel_fades := PackedFloat32Array()
var _tunnel_count := 0
var _lanes := MultiMeshInstance3D.new()
var _lane_material: ShaderMaterial
var _storms := PackedVector4Array()
var _storm_strengths := PackedFloat32Array()
var _crest_strengths := PackedFloat32Array()
var _storm_count := 0
var _crest_storms := PackedVector4Array()
var _crest_storm_count := 0
var _overlap := false
var _light_count := 0
var _light_origins := PackedVector4Array()
var _light_vectors := PackedVector4Array()
var _near := HeightWindow.new(GRID_SIZE, CELL_M)
var _far := HeightWindow.new(FAR_GRID_SIZE, FAR_CELL_M)


func _ready() -> void:
	top_level = true
	_storms.resize(MAX_STORMS)
	_storm_strengths.resize(MAX_STORMS)
	_crest_strengths.resize(MAX_STORMS)
	_crest_storms.resize(MAX_STORMS)
	_tunnel_lines.resize(MAX_TUNNELS)
	_tunnel_shapes.resize(MAX_TUNNELS)
	_tunnel_fades.resize(MAX_TUNNELS)
	_light_origins.resize(MAX_LIT_SEGMENTS)
	_light_vectors.resize(MAX_LIT_SEGMENTS)
	if not track_node_path.is_empty():
		_track_node = get_node_or_null(track_node_path) as Node3D
	_material.shader = SAND_SHADER
	_material.set_shader_parameter("field_width", FIELD_WIDTH)
	_far_material.shader = SAND_SHADER
	_far_material.set_shader_parameter("field_width", FAR_WIDTH)
	_far_material.set_shader_parameter("distant", true)
	_far_material.set_shader_parameter("sand_noise", SAND_NOISE)
	_far_material.set_shader_parameter("cell_m", FAR_CELL_M)
	_far_material.set_shader_parameter("ground", _far.texture)
	_dust_material.shader = DUST_SHADER
	for material in [_material, _dust_material]:
		material.set_shader_parameter("cell_m", CELL_M)
		material.set_shader_parameter("ground", _near.texture)
		material.set_shader_parameter("sand_noise", SAND_NOISE)

	# Segments let each stream bend with the slope instead of facing the camera.
	var strip := PlaneMesh.new()
	strip.subdivide_width = 11
	strip.subdivide_depth = 2
	_sand.name = "AirborneSand"
	_setup_batch(_sand, strip, _material, STREAMS * 2, 1)
	_sand.multimesh.visible_instance_count = STREAMS
	_material.set_shader_parameter("base_streams", STREAMS)
	add_child(_sand)

	var wide_strip := PlaneMesh.new()
	wide_strip.subdivide_width = 5
	_far_sand.name = "DistantSand"
	_setup_batch(_far_sand, wide_strip, _far_material, FAR_STREAMS, 1, FAR_WIDTH)
	_sand.add_child(_far_sand)
	# Reuse the same terrain window and grain texture for longer spiralling streams.
	_spiral_material = _far_material.duplicate() as ShaderMaterial
	_spiral_material.set_shader_parameter("spiral", true)
	var curl := PlaneMesh.new()
	curl.subdivide_width = 63
	curl.subdivide_depth = 2
	_spirals.name = "SpirallingSand"
	_setup_batch(_spirals, curl, _spiral_material, MAX_STORMS * 12, 1, FAR_WIDTH)
	_spirals.multimesh.visible_instance_count = 0
	_far_sand.add_child(_spirals)
	_lane_material = _far_material.duplicate() as ShaderMaterial
	_lane_material.set_shader_parameter("tunnel_lane", true)
	_lanes.name = "TunnelSand"
	_setup_batch(_lanes, curl, _lane_material, MAX_TUNNELS * LANES, 1, FAR_WIDTH)
	_lanes.multimesh.visible_instance_count = 0
	_sand.add_child(_lanes)
	_setup_plumes()

	# Dust and heavier grains travel together, then separate in each eddy.
	var dust := MultiMeshInstance3D.new()
	dust.name = "WindDust"
	_setup_batch(dust, QuadMesh.new(), _dust_material, EDDIES, PARTICLES_PER_EDDY)
	_sand.add_child(dust)
	_process(0.0)


func _setup_plumes() -> void:
	# Use world-space anchors even as the parent moves with the rider.
	var plume_strip := PlaneMesh.new()
	plume_strip.subdivide_width = 7
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = plume_strip
	var side := (2 * TerrainManager.LOAD_RADIUS + 1) * ChunkBuilder.CRESTS_PER_SIDE
	batch.instance_count = side * side
	batch.visible_instance_count = 0
	_plume_material.shader = PLUME_SHADER
	_plume_material.set_shader_parameter(&"sand_noise", SAND_NOISE)
	_plumes.name = "CrestPlumes"
	_plumes.top_level = true
	_plumes.multimesh = batch
	_plumes.material_override = _plume_material
	_plumes.extra_cull_margin = 95.0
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
	if _track_node == null or _wind_field == null or _terrain == null:
		_sand.hide()
		_clear_haze()
		return

	global_position = _track_node.global_position
	var wind := _wind_field.get_wind_at(global_position)
	if storm_alignment > 0.0:
		# Rotate instead of cancelling opposing winds halfway through the turn.
		var heading := wind.normalized() if wind.length_squared() > 0.0001 else storm_direction
		var turn := heading.signed_angle_to(storm_direction, Vector3.UP)
		wind = heading.rotated(Vector3.UP, turn * storm_alignment) * (wind.length() + storm_boost)
	_sand.multimesh.visible_instance_count = STREAMS + ceili(STREAMS * storm_surge)
	for layer in [_material, _far_material, _plume_material]:
		layer.set_shader_parameter("surge", storm_surge)
	var speed := wind.length()
	var strength := smoothstep(0.0, 8.0, speed)
	_sand.visible = strength > 0.001
	if not _sand.visible:
		_clear_haze()
		if _light_count > 0:
			_update_laser_light(0.0)
		return

	var pos := Vector2(global_position.x, global_position.z)
	_near.update(_terrain, pos)
	_update_tunnels(pos)
	_far_sand.visible = distant_sand
	if distant_sand or _tunnel_count > 0:
		_far.update(_terrain, pos)
	# Integrate the wind vector so a change of direction bends existing paths.
	_drift += wind * delta
	_travel += speed * delta
	var direction := Vector2(wind.x, wind.z).normalized()
	_update_whirlwinds(pos)
	_update_distant_wind(pos, direction, strength * sand_opacity if distant_sand else 0.0)
	_update_laser_light(strength)
	for material in [_material, _dust_material, _far_material, _spiral_material, _lane_material]:
		material.set_shader_parameter("drift", _drift)
		material.set_shader_parameter("travel", _travel)
		material.set_shader_parameter("wind_dir", direction)
		material.set_shader_parameter("strength", strength)
		material.set_shader_parameter("sand_opacity", sand_opacity)


func _update_tunnels(pos: Vector2) -> void:
	var count := 0
	# Visual membership lasts through the pickup fade, after gameplay forces stop.
	for tunnel in get_tree().get_nodes_in_group("sand_tunnels"):
		if not tunnel.is_visible_in_tree() or tunnel.is_queued_for_deletion():
			continue
		var route = tunnel.sand_route
		var nearest := Geometry2D.get_closest_point_to_segment(pos, route.start, route.finish)
		if pos.distance_to(nearest) > 155.0 + absf(route.bend) + 13.0 * route.size_multiplier:
			continue
		_tunnel_lines[count] = Vector4(route.start.x, route.start.y, route.finish.x, route.finish.y)
		_tunnel_shapes[count] = Vector4(route.bend, route.size_multiplier, tunnel._fronts.x, tunnel._fronts.y)
		_tunnel_fades[count] = tunnel.sand_opacity
		count += 1
		if count == MAX_TUNNELS:
			break
	if count == 0 and _tunnel_count == 0:
		return
	_tunnel_count = count
	_lanes.multimesh.visible_instance_count = count * LANES
	for material in [_material, _dust_material, _far_material, _lane_material]:
		_send_tunnels(material, count)


func _send_tunnels(material: ShaderMaterial, count: int) -> void:
	material.set_shader_parameter("tunnel_count", count)
	if count > 0:
		material.set_shader_parameter("tunnel_lines", _tunnel_lines)
		material.set_shader_parameter("tunnel_shapes", _tunnel_shapes)
		material.set_shader_parameter("tunnel_fades", _tunnel_fades)


func _touches_tunnel(center: Vector2, reach: float) -> bool:
	for i in _tunnel_count:
		var line := _tunnel_lines[i]
		var shape := _tunnel_shapes[i]
		var point := Geometry2D.get_closest_point_to_segment(center, Vector2(line.x, line.y), Vector2(line.z, line.w))
		# Conservative bounds include the S-bend, flared mouth and dispersing tail.
		if center.distance_to(point) <= reach + absf(shape.x) + 26.0 + 17.0 * shape.y:
			return true
	return false


func _update_whirlwinds(pos: Vector2) -> void:
	var count := 0
	var crest_count := 0
	var overlap := false
	for storm in get_tree().get_nodes_in_group("sand_whirlwinds"):
		if not storm.is_visible_in_tree():
			continue
		var center := Vector2(storm.global_position.x, storm.global_position.z)
		var radius: float = storm.core_diameter * 0.5
		var reach := 30.0 + 3.0 * radius
		var distance := pos.distance_to(center)
		if distance > reach + 520.0:
			continue
		var data := Vector4(center.x, center.y, radius, reach)
		if crest_count < MAX_STORMS:
			_crest_storms[crest_count] = data
			_crest_strengths[crest_count] = storm.sand_strength
			crest_count += 1
		# Only ridge plumes are visible beyond the local sand window.
		if distance > reach + 145.0:
			continue
		overlap = overlap or _touches_tunnel(center, reach)
		_storms[count] = data
		_storm_strengths[count] = storm.sand_strength
		count += 1
		if count == MAX_STORMS:
			break
	if crest_count != _crest_storm_count:
		_plume_material.set_shader_parameter("storm_count", crest_count)
		_crest_storm_count = crest_count
	if crest_count > 0:
		_plume_material.set_shader_parameter("storms", _crest_storms)
		_plume_material.set_shader_parameter("storm_strengths", _crest_strengths)
	if overlap or _overlap:
		_send_tunnels(_spiral_material, _tunnel_count if overlap else 0)
		_lane_material.set_shader_parameter("storm_count", count if overlap else 0)
		if overlap:
			_lane_material.set_shader_parameter("storms", _storms)
			_lane_material.set_shader_parameter("storm_strengths", _storm_strengths)
		_overlap = overlap
	if count == 0 and _storm_count == 0:
		return
	_storm_count = count
	_spirals.multimesh.visible_instance_count = count * 12
	for material in [_material, _dust_material, _far_material, _spiral_material]:
		material.set_shader_parameter("storm_count", count)
		if count > 0:
			material.set_shader_parameter("storms", _storms)
			material.set_shader_parameter("storm_strengths", _storm_strengths)


func _clear_haze() -> void:
	if is_instance_valid(_terrain):
		_terrain.set_dust_flow(Vector3.ZERO)


func _exit_tree() -> void:
	_clear_haze()


func _update_distant_wind(pos: Vector2, direction: Vector2, opacity: float) -> void:
	_terrain.set_dust_flow(Vector3(_drift.x, _drift.z, opacity * distant_haze_opacity))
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
			_plumes.multimesh.set_instance_transform(count, Transform3D(Basis.IDENTITY, point))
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
					Vector3(_drift.x, _drift.z, strength * sand_opacity))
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
	for material in [_material, _dust_material, _far_material, _spiral_material, _lane_material]:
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
