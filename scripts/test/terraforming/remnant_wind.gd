extends Node3D

## One infrequent gust at the nearest damaged fitting. Keep distant sites
## dormant, including any cached terrain tile outside the tree.
const RANGE_M := 94.0
const BOUNDS := AABB(Vector3(-10, -21, -10), Vector3(20, 24, 20))
const STRAIN := preload("res://assets/audio/mars/eden_steel.wav")
var sockets: PackedVector3Array
var salt: bool
var _timer := Timer.new()
var _rng := RandomNumberGenerator.new()
var _paint: ShaderMaterial
var _cooldown := 0.0
var _dust: GPUParticles3D
var _chips: GPUParticles3D
var _creak: AudioStreamPlayer3D


func _init(points: PackedVector3Array, seed_value: int, saline: bool, paint: ShaderMaterial) -> void:
	name = "Wind at the break"
	sockets = points
	salt = saline
	_paint = paint
	_rng.seed = hash([seed_value, "wind at the break"])
	_timer.wait_time = _rng.randf_range(0.45, 0.78)
	_timer.autostart = true
	_timer.timeout.connect(_gust)
	add_child(_timer)


func _exit_tree() -> void:
	# A cached chunk can return minutes later. Never resume a half-played
	# sound or keep the previous gust's direction on a newly visible cable.
	if _creak:
		_creak.stop()
	_paint.set_shader_parameter(&"cable_wind", Vector2.ZERO)
	_cooldown = 0.0


func _gust() -> void:
	_cooldown -= _timer.wait_time
	var camera := get_viewport().get_camera_3d()
	if not camera or not is_visible_in_tree():
		return
	var anchor := Vector3.INF
	var best := RANGE_M * RANGE_M
	for socket in sockets:
		var point: Vector3 = get_parent_node_3d().to_global(socket)
		var d := camera.global_position.distance_squared_to(point)
		if d < best:
			anchor = point
			best = d
	if not anchor.is_finite():
		return
	var field := get_tree().get_first_node_in_group(&"wind_field") as WindField
	var wind := field.get_wind_at(anchor) if field else Vector3(6, 0, 2)
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	var flow := get_parent_node_3d().global_basis.inverse() * wind
	var sway := Vector2(flow.x, flow.z).limit_length(10.0) / 8.0
	_paint.set_shader_parameter(&"cable_wind", Vector2.ZERO if reduced else sway)
	if wind.length_squared() < 1.0 or _cooldown > 0.0:
		return
	_cooldown = _rng.randf_range(7.5, 14.0)
	global_transform = Transform3D(Basis.IDENTITY, anchor)
	reset_physics_interpolation()
	if not _creak:
		_creak = AudioStreamPlayer3D.new()
		_creak.stream = STRAIN
		_creak.bus = &"Ambience"
		_creak.unit_size = 19.0
		_creak.max_distance = RANGE_M
		_creak.volume_db = -16.0
		_creak.max_db = -13.0
		add_child(_creak)
	_creak.pitch_scale = _rng.randf_range(0.77, 1.08)
	_creak.play()
	if reduced:
		return
	if not _dust:
		_make_emitters()
	var fines := _dust.process_material as ParticleProcessMaterial
	fines.direction = (wind * 0.26 + Vector3.DOWN).normalized()
	fines.gravity = wind.limit_length(9.0) * 0.16 + Vector3.DOWN * 1.2
	_dust.restart()
	_chips.restart()


func _make_emitters() -> void:
	_dust = GPUParticles3D.new()
	SandParticleVfx.configure_gpu_impact_dust(_dust)
	_dust.amount = 11
	_dust.lifetime = 2.1
	_dust.explosiveness = 0.64
	_dust.visibility_aabb = BOUNDS
	_dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var fines := _dust.process_material as ParticleProcessMaterial
	fines.emission_sphere_radius = 0.32
	fines.initial_velocity_min = 0.45
	fines.initial_velocity_max = 1.8
	fines.spread = 31.0
	fines.scale_min = 0.43
	fines.scale_max = 1.15
	if salt:
		SandParticleVfx.Profile.new(Vector3(0.44, 0.28, 0.19), Vector3(0.88, 0.79, 0.6), 0.81).apply_to(_dust)
	else:
		SandParticleVfx.debris.apply_to(_dust)
	add_child(_dust)

	_chips = GPUParticles3D.new()
	_chips.emitting = false
	_chips.one_shot = true
	_chips.amount = 6
	_chips.lifetime = 1.94
	_chips.explosiveness = 0.76
	_chips.visibility_aabb = BOUNDS
	_chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var grit := ParticleProcessMaterial.new()
	grit.direction = Vector3.DOWN
	grit.spread = 74.0
	grit.initial_velocity_min = 0.45
	grit.initial_velocity_max = 1.8
	grit.gravity = Vector3.DOWN * 8.4
	grit.scale_min = 0.35
	grit.scale_max = 1.0
	grit.angular_velocity_min = -263.0
	grit.angular_velocity_max = 310.0
	grit.particle_flag_rotate_y = true
	_chips.process_material = grit
	var chip := BoxMesh.new()
	chip.size = Vector3(0.12, 0.073, 0.19)
	var finish := StandardMaterial3D.new()
	finish.albedo_color = Color("cbbba2") if salt else Color("835139")
	chip.material = finish
	_chips.draw_pass_1 = chip
	add_child(_chips)
