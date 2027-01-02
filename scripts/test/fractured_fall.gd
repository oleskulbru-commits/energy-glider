extends Node3D

## Presentation only. The glider decides when the fall is fatal and owns
## all subsequent physics. Keep the lens above the lip as the wreck falls.
const Board := preload("res://scripts/test/fractured_wasteland_glider.gd")
const Rock := preload("res://scripts/test/badlands_rock_mesh.gd")
const SOCKET := ^"Visual/GliderSkin/Model/GliderRoot/GliderBoard/ThrusterSocket"
const LOST := 0.86

var active := false
var elapsed := 0.0
var _age := 0.0
var _lip := 0.0
var _back := Vector3.ZERO
var _rest: Transform3D
var _flare := MeshInstance3D.new()
var _lamp := ShaderMaterial.new()
var _chips := MultiMeshInstance3D.new()
var _falling := ShaderMaterial.new()
var _socket: Node3D
var _visual: Node3D
var _health: Node3D
var _was_visible := true
var _show_health := true
var _clearance := 1.0


func setup(board: Board) -> void:
	_socket = board.get_node(SOCKET)
	_visual = board.get_node("Visual")
	_health = board.get_node("PlayerHealthBar")
	_lamp.shader = preload("res://shaders/test/fractured_ember.gdshader")
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * 5.8
	quad.material = _lamp
	_flare.mesh = quad
	_flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flare)
	_falling.shader = preload("res://shaders/test/fractured_debris.gdshader")
	var chip := Rock.new(3817)
	chip.rock(Vector3.ZERO, Vector3(1.0, 0.6, 0.8),
		[-0.91, 0.56, -0.33, 1.02, 0.45, 0.85, 0.89, 0.31], 6, 0.18, -0.35)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = chip.finish(_falling, 0.025)
	batch.use_custom_data = true
	batch.instance_count = 63
	var rng := RandomNumberGenerator.new()
	rng.seed = 2851
	for i in batch.instance_count:
		var r := rng.randf_range(0.035, 0.12) * (1.69 if i < 9 else 0.69)
		var offset := Vector3(rng.randfn(0.0, 1.2), rng.randf_range(-1.3, 0.15), -rng.randf() * 2.5)
		batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * r), offset))
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	batch.custom_aabb = AABB(Vector3(-20, -100, -155), Vector3(40, 110, 160))
	_chips.multimesh = batch
	_chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_chips)
	hide()


func reset() -> void:
	if not active:
		return
	active = false
	elapsed = 0.0
	_age = 0.0
	_clearance = 1.0
	_visual.visible = _was_visible
	_health.visible = _show_health
	hide()


func _begin(board: Board, camera: GliderCamera) -> void:
	active = true
	_lip = board.global_position.y + board.fall_depth
	_back = -camera.get_forward_flat()
	_was_visible = _visual.visible
	_show_health = _health.visible
	_health.hide()
	var v := board.linear_velocity
	v.y = 0.0
	_chips.global_position = board.global_position
	_chips.global_position.y = _lip
	_chips.global_basis = Basis.looking_at(v.normalized() if v.length() > 0.1 else -_back)
	_falling.set_shader_parameter("speed", minf(v.length(), 52.0))
	show()


func track(board: Board, camera: GliderCamera, delta: float) -> void:
	if not active:
		_begin(board, camera)
	_age += delta
	var depth := board.fall_depth
	var p := board.global_position
	var ended := board.is_run_ended()
	if elapsed == 0.0:
		var ease := smoothstep(0.05, 7.8, depth)
		# Shorten only the horizontal boom if a wall gets between the rider
		# and the lens. The camera remains up in the opening on narrow falls.
		var pivot := Vector3(p.x, _lip + 6.5, p.z)
		var boom := _back * (6.2 + 4.0 * smoothstep(7.0, 27.0, depth))
		var space := get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(p, pivot + boom, 1, [board.get_rid()])
		var clear := 1.0
		for j in 4:
			if space.intersect_ray(query).is_empty():
				break
			clear *= 0.48
			query.to = pivot + boom * clear
		_clearance = lerpf(_clearance, clear, 1.0 - exp(-delta * (22.0 if clear < _clearance else 5.0)))
		var pos := pivot + boom * _clearance
		var aim := p + Vector3.UP * (1.2 - smoothstep(1.0, 21.0, depth))
		var view := Transform3D(Basis.looking_at(aim - pos), pos)
		_rest = camera.global_transform.interpolate_with(view, ease)
	if ended:
		elapsed += delta
	camera.global_transform = _rest
	camera.fov = lerpf(camera.fov, 57.0, smoothstep(0.2, 25.0, depth))
	if elapsed >= LOST:
		hide()
		return
	# Follow the last few metres with the lens, keeping the rim fixed.
	if ended:
		var turn := 1.0 - exp(-delta * 4.0 * (1.0 - smoothstep(0.1, LOST, elapsed)))
		var sight := (p - _rest.origin).normalized()
		if absf(sight.y) < 0.9999:
			_rest.basis = _rest.basis.slerp(Basis.looking_at(sight), turn)
		camera.global_basis = _rest.basis
	_falling.set_shader_parameter("seconds", _age)
	_flare.global_position = _socket.global_position + _socket.global_position.direction_to(camera.global_position) * 0.36
	var strength := smoothstep(2.0, 17.0, depth) * (1.0 - smoothstep(0.31, LOST, elapsed))
	_lamp.set_shader_parameter("intensity", strength)
	if elapsed > 0.38:
		_visual.hide()
