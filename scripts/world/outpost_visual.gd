extends Node3D

signal ground_light_changed(light: Vector4)

## The playable ridge and the horizon mesh can have very different heights.
## The distant sand starts at world Y = -6 m, below the playable valleys.
const FOUNDATION_FLOOR_Y := -8.0
const LEG_RADIUS := 16.6
const LEG_ROTATION := deg_to_rad(70.0)
const PIER_DEPTH := 20.0
const BAY_HEIGHT := PIER_DEPTH / 4.0
const BEAM_SPAN := 9.0
const STEEL := preload("res://assets/materials/tower_steel.tres")
const Density := preload("res://scripts/materials/texel_density.gd")
const DuneSurface := preload("res://scripts/materials/dune_surface.gd")
const STATION_GROUPS := [&"shaft_a", &"shaft_b", &"shoe_a", &"shoe_b", &"shoe_c", &"shoe_d"]

@export var base_contact: Texture2D
@export var shoe_contact: Texture2D
@export var drift_mesh: ArrayMesh

static var _sand: ShaderMaterial
static var _sand_seed: int
static var _foundations: ArrayMesh
static var _frame_shape: ConcavePolygonShape3D
static var _tower_shape: ConcavePolygonShape3D
static var _radar_shape: ConcavePolygonShape3D
var _drifts: MeshInstance3D
var _fitted_at := Vector3.INF
var ground_light := Vector4.ZERO
@onready var _footings := MeshInstance3D.new()
@onready var _foundation_collision: CollisionShape3D = $TowerCollision/Foundations


func _ready() -> void:
	for clock: DayNightCycle in get_tree().get_nodes_in_group(&"tower_lighting"):
		if clock.get_viewport() == get_viewport():
			clock.tower_light.bind(self)
			break
	# The low-poly silhouette keeps the openings between the legs. Share it
	# across towers and keep it solid through LOD changes and shield removal.
	if _tower_shape == null:
		_tower_shape = ($Horizon as MeshInstance3D).mesh.create_trimesh_shape()
	$TowerCollision/Structure.shape = _tower_shape
	if _foundations == null:
		_foundations = _build_foundations()
	# All three tower models sit on the same foundation, including Horizon.
	_footings.name = "Foundations"
	_footings.mesh = _foundations
	add_child(_footings)
	add_child(ground_contact(Vector3.ZERO, base_contact))
	for i in 4:
		# Each shoe turns by a quarter turn. Keep all four wakes downwind.
		var axis := Basis(Vector3.UP, LEG_ROTATION + i * TAU / 4.0).z
		add_child(ground_contact(axis * LEG_RADIUS, shoe_contact))
	_fit_foundations()
	set_notify_transform(true)


static func ground_contact(center: Vector3, cover: Texture2D) -> Decal:
	# Stay on the rendered slope, even where an exposed pier extends below
	# the tower. Keep these outside _footings so its vertical scale is irrelevant.
	var patch := Decal.new()
	patch.position = center
	patch.size = Vector3(cover.get_width() / Density.WORLD, 32.0, cover.get_height() / Density.WORLD)
	patch.texture_albedo = cover
	patch.cull_mask = TerrainManager.GROUND_LIGHT_MASK
	patch.upper_fade = 0.08
	patch.lower_fade = 0.08
	patch.normal_fade = 0.5
	patch.distance_fade_enabled = true
	patch.distance_fade_begin = 90.0
	patch.distance_fade_length = 60.0
	return patch


func fit_to_terrain(terrain: TerrainManager) -> void:
	# The spawner snaps twice. Fit once per placement, outside the frame loop.
	if _fitted_at == global_position:
		return
	_fitted_at = global_position
	ground_light = terrain.sample_tower_ground(global_position)
	for path in [^"Structure", ^"Approach", ^"Horizon", ^"ServiceWorks", ^"Radar/Receiver", ^"Radar/Silhouette"]:
		get_node(path).set_instance_shader_parameter(&"tower_ground", ground_light)
	ground_light_changed.emit(ground_light)
	_fit_drifts(terrain)


func _fit_drifts(terrain: TerrainManager) -> void:
	if _drifts == null:
		# A new campaign can use a different seed from the menu backdrop.
		if _sand == null or _sand_seed != terrain.world_seed:
			_sand_seed = terrain.world_seed
			_sand = ShaderMaterial.new()
			_sand.shader = preload("res://shaders/tower_drifts.gdshader")
			DuneSurface.bind_sand(_sand, preload("res://assets/materials/sand.tres"), terrain.world_seed)
		_drifts = MeshInstance3D.new()
		_drifts.name = "SandDrifts"
		_drifts.mesh = drift_mesh
		_drifts.material_override = _sand
		_drifts.layers |= TerrainManager.GROUND_LIGHT_MASK
		_drifts.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_drifts.visibility_range_end = 100.0
		add_child(_drifts)
	var stations: PackedVector2Array = drift_mesh.get_meta(&"stations")
	var bounds := drift_mesh.get_aabb()
	for i in STATION_GROUPS.size():
		var heights := Vector4.ZERO
		for j in 4:
			var point := stations[i * 4 + j]
			heights[j] = terrain.sample_height(global_position.x + point.x, global_position.z + point.y) - global_position.y
			bounds = bounds.expand(Vector3(point.x, heights[j], point.y))
		_drifts.set_instance_shader_parameter(STATION_GROUPS[i], heights)
	_drifts.custom_aabb = bounds.grow(2.0)


func configure_relay(index: int, bonus: bool) -> void:
	$ServiceWorks.set_instance_shader_parameter(&"relay_number", -1 if bonus else clampi(index, 0, 99))
	for path in [^"Structure", ^"Approach", ^"Horizon"]:
		get_node(path).set_instance_shader_parameter(&"bonus_relay", bonus)
	$Radar.visible = bonus
	# Only the bonus towers need the extra collision, even after the shield goes down.
	if bonus and _radar_shape == null:
		_radar_shape = $Radar/Silhouette.mesh.create_trimesh_shape()
	$TowerCollision/Radar.shape = _radar_shape if bonus else null


func _notification(what: int) -> void:
	# The spawner sets the position and snaps to the dune after adding the tower.
	if what == NOTIFICATION_TRANSFORM_CHANGED and is_node_ready():
		_fit_foundations()


func _fit_foundations() -> void:
	var stretch := maxf(1.0, (global_position.y - FOUNDATION_FLOOR_Y) / PIER_DEPTH)
	if _foundation_collision.shape != null and is_equal_approx(_footings.scale.y, stretch):
		return
	_footings.scale.y = stretch
	if stretch == 1.0:
		_foundation_collision.shape = _frame_shape
		return
	# Bake the pier height into the faces to keep the physics transform unscaled.
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(_footings.transform * _frame_shape.get_faces())
	_foundation_collision.shape = shape


static func _build_foundations() -> ArrayMesh:
	# Match the tower steel in world space so taller piers don't stretch it.
	var material := STEEL.duplicate() as StandardMaterial3D
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE * Density.world_scale(material.albedo_texture)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var core := CylinderMesh.new()
	core.radial_segments = 12
	core.rings = 0
	core.top_radius = 6.75
	core.bottom_radius = 6.75
	core.height = PIER_DEPTH + 0.1
	var offset := Vector3.DOWN * (PIER_DEPTH - 0.1) * 0.5
	surface.append_from(core, 0, Transform3D(Basis.IDENTITY, offset))
	var pier := BoxMesh.new()
	pier.size = Vector3(2.84, core.height, 2.68)
	var tie := BoxMesh.new()
	tie.size = Vector3(0.56, 0.48, BEAM_SPAN)
	var brace := BoxMesh.new()
	brace.size = Vector3(0.48, 0.4, Vector2(BEAM_SPAN, BAY_HEIGHT).length())
	var slope := Basis(Vector3.RIGHT, atan2(BAY_HEIGHT, BEAM_SPAN))
	var shoes: Array[Transform3D] = []
	for i in 4:
		var orientation := Basis(Vector3.UP, LEG_ROTATION + i * TAU / 4.0)
		var shoe := Transform3D(orientation, orientation.z * LEG_RADIUS)
		shoes.append(shoe)
		surface.append_from(pier, 0, shoe.translated_local(offset))
		for bay in 4:
			var depth := 0.18 + bay * BAY_HEIGHT
			var span := shoe.translated_local(Vector3(0, -depth, -5.8))
			surface.append_from(tie, 0, span)
			var diagonal := Transform3D(slope, Vector3.DOWN * BAY_HEIGHT * 0.5)
			surface.append_from(brace, 0, span * diagonal)

	# Keep the load-bearing frame in the distance LOD. The lighter trim shares
	# its surface up close, so distance changes never hide the piers.
	var frame_mesh := surface.commit()
	_frame_shape = frame_mesh.create_trimesh_shape()
	var frame := frame_mesh.surface_get_arrays(0)
	var rib := BoxMesh.new()
	rib.size = Vector3(0.32, core.height, 0.32)
	var collar := BoxMesh.new()
	collar.size = Vector3(3.38, 0.24, 3.2)
	for shoe in shoes:
		for x in [-1.4, 1.4]:
			for z in [-1.32, 1.32]:
				surface.append_from(rib, 0, shoe.translated_local(offset + Vector3(x, 0, z)))
		for ring in 8:
			var depth := 0.18 + ring * BAY_HEIGHT * 0.5
			surface.append_from(collar, 0, shoe.translated_local(Vector3.DOWN * depth))

	var arrays := surface.commit_to_arrays()
	var colors := PackedColorArray()
	colors.resize(arrays[Mesh.ARRAY_VERTEX].size())
	colors.fill(Color("514b47").srgb_to_linear())
	var trim := Color("898076").srgb_to_linear()
	for i in range(frame[Mesh.ARRAY_VERTEX].size(), colors.size()):
		colors[i] = trim
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {0.45: frame[Mesh.ARRAY_INDEX]})
	mesh.surface_set_material(0, material)
	return mesh
