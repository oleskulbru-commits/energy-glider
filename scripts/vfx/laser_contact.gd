extends MeshInstance3D

## One shared material, with independent ignition, damage pulses and cooling.
const COOL_SEC := 0.23
static var _quad: QuadMesh
var _remaining := 0.0
var _duration := 0.0
var _cooling := false


func _init() -> void:
	if not _quad:
		var material := ShaderMaterial.new()
		material.shader = preload("res://assets/vfx/shaders/laser_contact.gdshader")
		material.render_priority = 2
		material.set_shader_parameter(&"vapor_noise", preload("res://assets/materials/vfx/sand_noise.tres"))
		_quad = QuadMesh.new()
		_quad.material = material
	mesh = _quad
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 2.5
	hide()


func _ready() -> void:
	# Godot enables _process on tree entry, after _init. A new contact
	# has no pulse duration yet, but a flash can also start before entry.
	set_process(_remaining > 0.0)


func flash(duration: float, critical := false) -> void:
	_duration = duration
	_remaining = duration
	set_instance_shader_parameter(&"pulse", float(duration > 0.0))
	set_instance_shader_parameter(&"critical", float(critical))
	set_process(duration > 0.0)


func cool() -> void:
	_cooling = true
	_remaining = COOL_SEC
	set_instance_shader_parameter(&"pulse", 0.0)
	set_process(true)


func _process(delta: float) -> void:
	_remaining = maxf(0.0, _remaining - delta)
	if _cooling:
		set_instance_shader_parameter(&"heat", _remaining / COOL_SEC)
		if _remaining <= 0.0:
			queue_free()
	else:
		set_instance_shader_parameter(&"pulse", pow(_remaining / _duration, 2.0))
		if _remaining <= 0.0:
			set_process(false)
