extends MultiMeshInstance3D

const DUST := preload("res://shaders/whirlwind.gdshader")
const Sand := preload("res://scripts/world/quicksand_field.gd")
const RIM_BUFFER := 6.0
const JUMP_BUFFER := 50.0
const Jump := TerrainManager.JumpDune
var _ramp := Rect2()
var _sand: Sand
const DIAMETERS := [20, 40, 60, 80, 100]
const SPEEDS := [Vector2(12, 20), Vector2(10, 17), Vector2(8, 14), Vector2(6, 11), Vector2(4, 8)]
var anchor: Vector2
var core_diameter: float
var terrain: TerrainManager
var dust_material := ShaderMaterial.new()
var formation_seconds: float
var dissipation_seconds: float
var sand_strength := 0.0
var _formation := 0.0
var _dissipation := 0.0
var _dispersing := false
var _spin_clock := 0.0
var _rng := RandomNumberGenerator.new()
var _cruise: float
var _turn_rate: float
var _heading := Vector2.UP
var _offset := Vector2(24, 18)
var _drift := 0.0
var _drift_target := 0.0
var _drift_timer := 0.0
var _gust_time: float
var _gust_duration: float
var _gust_strength: float


func configure(world: TerrainManager, sand: Sand, center: Vector2, diameter: int, motion_seed: int) -> void:
	terrain = world
	_sand = sand
	anchor = center
	core_diameter = diameter
	_rng.seed = motion_seed
	_offset = Vector2.RIGHT.rotated(_rng.randf_range(0.0, TAU)) * 30.0
	_heading = _offset.orthogonal().normalized()


func _ready() -> void:
	add_to_group("active_whirlwinds")
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_range_end = 2300.0
	dust_material.shader = DUST
	add_to_group("sand_whirlwinds")
	var width_factor := core_diameter / 10.0
	var height_factor := sqrt(width_factor)
	var size_fraction := inverse_lerp(20.0, 100.0, core_diameter)
	formation_seconds = lerpf(7.0, 10.0, size_fraction)
	dissipation_seconds = lerpf(6.0, 8.0, size_fraction)
	var speeds: Vector2 = SPEEDS[DIAMETERS.find(int(core_diameter))]
	_cruise = _rng.randf_range(speeds.x, speeds.y)
	_turn_rate = lerpf(1.15, 0.28, size_fraction)
	_schedule_gust()
	dust_material.set_shader_parameter("spin_rate", lerpf(1.0, 0.68, size_fraction))
	dust_material.set_shader_parameter("width_factor", width_factor)
	dust_material.set_shader_parameter("height_factor", height_factor)
	var quad := QuadMesh.new()
	quad.material = dust_material
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = quad
	# Larger funnels need more airborne grains to fill their wider silhouette.
	batch.instance_count = 1900 + 150 * int(width_factor)
	var extent := Vector3(36 * width_factor, 20 * width_factor, 36 * width_factor)
	batch.custom_aabb = AABB(-extent, Vector3(2 * extent.x, extent.y + 70 * height_factor, 2 * extent.z))
	for i in batch.instance_count:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	multimesh = batch
	_avoid_sinkholes(_heading, 0.0)
	_avoid_jump(_heading, 0.0)
	_follow_dunes()
	_advance_funnel(0.0)


func disperse() -> void:
	if _dispersing:
		return
	_dispersing = true
	remove_from_group("active_whirlwinds")


func _advance_funnel(delta: float) -> void:
	# Freeze the growth stage if the E.O.N. is retrieved mid-formation.
	if _dispersing:
		_dissipation = minf(1.0, _dissipation + delta / dissipation_seconds)
		if _dissipation >= 1.0:
			queue_free()
	else:
		_formation = minf(1.0, _formation + delta / formation_seconds)
	sand_strength = smoothstep(0.0, 0.85, _formation) * (1.0 - smoothstep(0.0, 0.95, _dissipation))
	# Integrate speed rather than multiplying absolute shader time by a changing rate.
	_spin_clock += delta * lerpf(0.32, 1.0, sand_strength) * (1.0 - _dissipation)
	dust_material.set_shader_parameter("spin_clock", _spin_clock)
	dust_material.set_shader_parameter("formation", _formation)
	dust_material.set_shader_parameter("dissipation", _dissipation)


func pull_radius() -> float:
	return core_diameter * 0.8 + 20.0

func pull_strength(pos: Vector3) -> float:
	if _dispersing:
		return 0.0
	var radius := core_diameter * 0.5
	var distance := Vector2(pos.x - global_position.x, pos.z - global_position.z).length()
	var height := 56.0 * sqrt(core_diameter / 10.0) * maxf(0.05, smoothstep(0.18, 1.0, _formation))
	var vertical := 1.0 - smoothstep(height * 0.65, height, pos.y - global_position.y)
	return smoothstep(0.25, 1.0, _formation) * vertical * (1.0 - smoothstep(radius, pull_radius(), distance))


func _schedule_gust() -> void:
	_gust_time = -_rng.randf_range(5.0, 13.0)
	_gust_duration = _rng.randf_range(3.0, 6.0)
	_gust_strength = _rng.randf_range(0.12, 0.30)


func _physics_process(delta: float) -> void:
	_advance_funnel(delta)
	_gust_time += delta
	if _gust_time >= _gust_duration:
		_schedule_gust()
	var pulse := sin(PI * maxf(_gust_time, 0.0) / _gust_duration)
	var speed := _cruise * (1.0 + _gust_strength * pulse * pulse)

	# Drift around the original site independently of the rider.
	_drift_timer -= delta
	if _drift_timer <= 0.0:
		_drift_target = _rng.randf_range(-0.85, 0.85)
		_drift_timer = _rng.randf_range(2.0, 5.0)
	_drift = lerpf(_drift, _drift_target, 1.0 - exp(-_turn_rate * delta))
	var correction := atan((_offset.length() - 90.0) / 32.0)
	var desired := _offset.orthogonal().rotated(_drift - correction)
	desired = _avoid_sinkholes(desired.normalized(), speed)
	desired = _avoid_jump(desired, speed)
	var turn := _turn_rate * delta
	_heading = _heading.rotated(clampf(_heading.angle_to(desired), -turn, turn)).normalized()
	_offset += _heading * speed * delta
	_keep_outside_jump()
	_follow_dunes()


func reserve_jump(lip: Vector2) -> void:
	var deck := Rect2(lip - Vector2(Jump.BACK, Jump.HALF_WIDTH),
			Vector2(Jump.LENGTH + Jump.BACK, Jump.HALF_WIDTH * 2.0))
	if deck.grow(650.0).has_point(anchor):
		_ramp = deck


func _keep_outside_jump() -> Vector2:
	if not _ramp.has_area():
		return Vector2.INF
	var point := anchor + _offset
	var radial := point - point.clamp(_ramp.position, _ramp.end)
	if radial.is_zero_approx():
		# A new funnel may be seeded on the deck. Start off its nearer shoulder.
		var side := 1.0 if point.y >= _ramp.get_center().y else -1.0
		_offset.y = _ramp.get_center().y + side * (Jump.HALF_WIDTH + JUMP_BUFFER + core_diameter * 0.5) - anchor.y
		return Vector2(0.0, side * (JUMP_BUFFER + core_diameter * 0.5))
	var clearance := JUMP_BUFFER + core_diameter * 0.5
	if radial.length() < clearance:
		_offset += radial.normalized() * clearance - radial
		radial = radial.normalized() * clearance
	return radial


func _avoid_jump(desired: Vector2, speed: float) -> Vector2:
	if is_instance_valid(terrain.jump_dune):
		var lip := terrain.jump_dune.global_position
		reserve_jump(Vector2(lip.x, lip.z))
	var radial := _keep_outside_jump()
	if radial == Vector2.INF:
		return desired
	var gap := radial.length() - JUMP_BUFFER - core_diameter * 0.5
	var lead := 20.0 + 1.6 * speed / _turn_rate
	if gap >= lead:
		return desired
	var outward := radial.normalized()
	if desired.dot(outward) >= 0.0 and _heading.dot(outward) >= 0.0:
		return desired
	var tangent := outward.orthogonal()
	if tangent.dot(_heading) < 0.0:
		tangent = -tangent
	var around := (tangent + outward * 0.25).normalized()
	return desired.slerp(around, 1.0 - smoothstep(0.0, lead, gap))


func _avoid_sinkholes(desired: Vector2, speed: float) -> Vector2:
	var point := anchor + _offset
	var key := Vector2i((point / Sand.CHUNK).floor())
	# A rim can be in the adjacent chunk. Begin turning at least a turn radius early.
	var lead := 14.0 + 1.6 * speed / _turn_rate
	for x in range(-1, 2):
		for z in range(-1, 2):
			var site: Sand.Site = _sand.sites.get(key + Vector2i(x, z))
			if site == null:
				continue
			var radial := point - site.center
			var clearance := site.radius + core_diameter * 0.5 + RIM_BUFFER
			var gap := radial.length() - clearance
			if gap >= lead:
				continue
			var outward := radial.normalized() if not radial.is_zero_approx() else Vector2.RIGHT
			# Also handle a whirlwind starting inside a procedurally placed sinkhole.
			if gap < 0.0:
				_offset -= outward * gap
			var tangent := outward.orthogonal()
			if tangent.dot(_heading) < 0.0:
				tangent = -tangent
			var around := (tangent + outward * 0.25).normalized()
			if gap <= 0.0 and _heading.dot(outward) < 0.0:
				_heading = around
			if desired.dot(outward) >= 0.0 and _heading.dot(outward) >= 0.0:
				return desired
			return desired.slerp(around, 1.0 - smoothstep(0.0, lead, gap))
	return desired


func _follow_dunes() -> void:
	var x := anchor.x + _offset.x
	var z := anchor.y + _offset.y
	global_position = Vector3(x, terrain.sample_height(x, z), z)
	# Estimate the slope under the broad dust skirt separately from the funnel.
	var r := core_diameter * 0.5
	var slope := Vector2(
		terrain.sample_height(x + r, z) - terrain.sample_height(x - r, z),
		terrain.sample_height(x, z + r) - terrain.sample_height(x, z - r)
	) / core_diameter
	dust_material.set_shader_parameter("ground_slope", slope)
