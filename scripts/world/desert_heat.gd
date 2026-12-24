extends MeshInstance3D

## One camera-facing strip for both the flight camera and the title's own world.
const HEAT := preload("res://shaders/desert_heat.gdshader")
const NOISE := preload("res://assets/materials/vfx/sand_noise.tres")

var _material := ShaderMaterial.new()
var _wind: WindField
var _last_seconds := 0.0
var _drift := Vector2.ZERO
var _reduced := false


func _init(wind: WindField) -> void:
	name = "DesertHeat"
	_wind = wind
	mesh = QuadMesh.new()
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	# The vertex shader places the strip in view space, even far from the origin.
	RenderingServer.instance_set_ignore_culling(get_instance(), true)
	_material.shader = HEAT
	_material.set_shader_parameter(&"turbulence", NOISE)
	# Refract opaque scenery before dust, the sail, and combat effects blend in.
	_material.render_priority = Material.RENDER_PRIORITY_MIN
	material_override = _material
	add_to_group(&"preferences_listener")
	apply_preferences()


func apply_preferences() -> void:
	_reduced = GameSettings.preferences.get("reduced", false)
	if _reduced:
		hide()


static func intensity(phase: float, heat: float, darkness: float) -> float:
	# The simulation keeps a heat floor of 0.4 at night. Retain a little more
	# heat after a long day than at sunrise, then fade out before nightfall.
	var residual := lerpf(0.10, 0.25, smoothstep(0.15, 0.85, phase))
	var sun := inverse_lerp(0.4, 1.0, heat)
	return lerpf(residual, 1.0, sun) * (1.0 - smoothstep(0.97, 1.0, phase)) * (1.0 - darkness)


func update_heat(seconds: float, phase: float, heat: float, darkness: float) -> void:
	var delta := seconds - _last_seconds
	_last_seconds = seconds
	var amount := 0.0 if _reduced else intensity(phase, heat, darkness)
	visible = amount > 0.001
	if not visible:
		return
	# Use the local clock so pausing a run or suspending the title freezes the air.
	_drift += _wind.get_wind_direction() * _wind.wind_strength * delta
	_material.set_shader_parameter(&"air", Vector4(_drift.x, _drift.y, seconds, amount))
