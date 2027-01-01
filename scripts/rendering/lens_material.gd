extends ShaderMaterial

## One instance per camera. The title and staged campaign must not share optical state.
const MASK := preload("res://assets/materials/vfx/lens_mask.res")

var enabled := false
var allow_motion := true
var _reduced := false
var _seconds := 0.0
var _drift := Vector2.ZERO


func _init() -> void:
	shader = preload("res://shaders/flight_lens.gdshader")
	set_shader_parameter(&"lens_mask", MASK)


func configure() -> void:
	var mode := GameSettings.lens_effects()
	enabled = mode != GameSettings.LensEffects.OFF
	_reduced = GameSettings.preferences.get("reduced", false)
	allow_motion = not _reduced and GameSettings.preferences.get("shake", true)
	set_shader_parameter(&"intensity", 1.0 if mode == GameSettings.LensEffects.SUBTLE else 1.8)


static func project(camera: Camera3D, point: Vector3, energy: float, radius: float) -> Vector4:
	if camera.is_position_behind(point):
		return Vector4.ZERO
	# Camera projections are in canvas units, even when native TAA renders at 4K.
	var uv := camera.unproject_position(point) / camera.get_viewport().get_visible_rect().size
	var edge := minf(minf(uv.x, uv.y), minf(1.0 - uv.x, 1.0 - uv.y))
	return Vector4(uv.x, uv.y, energy * smoothstep(0.0, 0.055, edge), radius)


static func sunlight(camera: Camera3D, direction: Vector3, strength: float) -> Vector4:
	var low := 1.0 - smoothstep(0.02, 0.42, direction.y)
	var focal := 0.5 / tan(deg_to_rad(camera.fov * 0.5))
	return project(camera, camera.global_position + direction * 100.0,
			(0.74 + low * 0.35) * strength, 0.011 * focal)


func advance_wind(delta: float, camera: Camera3D, wind: Vector3) -> void:
	_seconds += delta
	var gust := 0.0
	if not _reduced:
		_drift += Vector2(wind.dot(camera.global_basis.x), -wind.dot(camera.global_basis.y)) * delta * 0.028
		gust = smoothstep(0.64, 1.0, sin(_seconds * 1.41) * 0.7 + sin(_seconds * 0.57) * 0.3)
		gust *= smoothstep(0.0, 8.0, wind.length())
	set_shader_parameter(&"drift", Vector3(_drift.x, _drift.y, gust))
