extends Node3D

## The sight and the wind field share this finite emitter-to-rider segment.
const Telegraph := preload("res://scripts/enemies/laser_drone_telegraph.gd")
const COOL_SEC := 1.45
const FLASH_SEC := 0.115
const SIGHT_SHADER := preload("res://shaders/drone_laser_sight.gdshader")
const LENS_SHADER := preload("res://shaders/drone_laser_lens.gdshader")
const NOISE := preload("res://assets/materials/vfx/sand_noise.tres")

var _socket: MuzzleFlash
var _pivot: Node3D
var _rest: Vector3
var _sight: MeshInstance3D
var _lens: MeshInstance3D
var _light := OmniLight3D.new()
var _vent: GPUParticles3D
var _cool_left := 0.0
var _aim_point := Vector3.ZERO


func warmup_draw() -> void:
	# Avoid registering a live sight with the wind field during loading.
	_build_visuals()
	_vent_heat()


func setup(socket: MuzzleFlash, pivot: Node3D) -> void:
	_socket = socket
	_pivot = pivot
	_rest = pivot.position
	top_level = true
	_build_visuals()
	_sight.add_to_group(&"drone_laser_light")
	cancel()


func _build_visuals() -> void:
	_lens = _quad("EmitterLens", LENS_SHADER)
	_sight = _quad("TargetingBeam", SIGHT_SHADER)
	_sight.top_level = true
	_sight.material_override.set_shader_parameter(&"sand_noise", NOISE)
	_light.omni_range = 3.4
	_light.light_color = Color(1.0, 0.14, 0.035)
	_light.shadow_enabled = false
	add_child(_light)


func _quad(label: String, shader: Shader) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = label
	node.mesh = QuadMesh.new()
	node.extra_cull_margin = 2.6
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.render_priority = 1
	node.material_override = mat
	add_child(node)
	return node


func _point_pivot(at: Vector3) -> void:
	var delta := at - _pivot.global_position
	if delta.length_squared() > 0.01:
		var up := Vector3.FORWARD if absf(delta.normalized().y) > 0.99 else Vector3.UP
		_pivot.look_at(at, up, true)


## Use the socket's actual transform, even far from the world origin.
## Restore the pose so a rejected lock never turns the barrel.
func muzzle_at(at: Vector3) -> Vector3:
	var previous := _pivot.transform
	_point_pivot(at)
	var origin := _socket.global_position
	_pivot.transform = previous
	return origin


func _aim(at: Vector3) -> void:
	_aim_point = at
	_point_pivot(at)
	global_position = _socket.global_position


func _beam(power: float, flash: float) -> void:
	var line := _aim_point - global_position
	_sight.visible = power > 0.001 and line.length_squared() > 0.25
	if not _sight.visible:
		return
	var axis := line.normalized()
	var side := axis.cross(Vector3.UP if absf(axis.y) < 0.99 else Vector3.FORWARD).normalized()
	_sight.global_transform = Transform3D(Basis(side, line, side.cross(axis)), global_position + line * 0.5)
	_sight.set_instance_shader_parameter(&"power", power)
	_sight.set_instance_shader_parameter(&"flash", flash)


func _shine(heat: float, flash: float, cooling: bool) -> void:
	_lens.set_instance_shader_parameter(&"heat", heat)
	_lens.set_instance_shader_parameter(&"discharge", flash)
	_lens.set_instance_shader_parameter(&"cooling", float(cooling))
	_light.light_energy = heat * 2.1 + flash * 7.0


func focus(at: Vector3, elapsed: float) -> void:
	show()
	_aim(at)
	var charge := clampf(elapsed / Telegraph.SHRINK_SEC, 0.0, 1.0)
	var intensity := 0.30 + 0.53 * charge
	if not Telegraph.power_on_lit(elapsed):
		intensity *= 0.09
	elif Telegraph.is_blinking(elapsed):
		intensity = 1.28 if Telegraph.brackets_visible(elapsed) else 0.38
	_shine(intensity, 0.0, false)
	_beam(intensity, 0.0)


func discharge(at: Vector3) -> void:
	show()
	_aim(at)
	_socket.flash()
	_cool_left = COOL_SEC
	set_process(true)
	_process(0.0)


func _process(delta: float) -> void:
	var before := COOL_SEC - _cool_left
	_cool_left = maxf(0.0, _cool_left - delta)
	var age := COOL_SEC - _cool_left
	var kick := smoothstep(0.0, 0.04, age) * (1.0 - smoothstep(0.04, 0.30, age))
	_pivot.position = _rest - _pivot.basis.z * (0.115 * kick)
	global_position = _socket.global_position
	var flash := pow(1.0 - smoothstep(0.0, FLASH_SEC, age), 2.0)
	_beam(flash, flash)
	_shine(0.81 * _cool_left / COOL_SEC, flash, true)
	if before < 0.17 and age >= 0.17:
		_vent_heat()
	if _cool_left <= 0.0:
		cancel()


func _vent_heat() -> void:
	if not _vent:
		_vent = GPUParticles3D.new()
		_vent.name = "CoolingVapor"
		_vent.emitting = false
		_vent.one_shot = true
		_vent.amount = 7
		_vent.lifetime = 0.58
		_vent.explosiveness = 0.53
		_vent.local_coords = false
		_vent.visibility_aabb = AABB(Vector3.ONE * -8, Vector3.ONE * 16)
		_vent.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var quad := QuadMesh.new()
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://shaders/drone_debris_smoke.gdshader")
		mat.set_shader_parameter(&"noise_map", NOISE)
		quad.material = mat
		_vent.draw_pass_1 = quad
		var proc := ParticleProcessMaterial.new()
		proc.direction = Vector3.UP
		proc.spread = 42.0
		proc.initial_velocity_min = 0.6
		proc.initial_velocity_max = 1.5
		_vent.process_material = proc
		add_child(_vent)
	var wind := get_tree().get_first_node_in_group(&"wind_field") as WindField
	var drift := wind.get_wind_at(global_position) if wind else Vector3.ZERO
	_vent.process_material.gravity = Vector3.UP + drift * 1.1
	_vent.restart()


func cancel() -> void:
	set_process(false)
	hide()
	_sight.hide()
	_cool_left = 0.0
	_pivot.position = _rest
