extends RefCounted

## Only the film takes pressure. The mast, battens and deploy rig retain their
## authored transforms, including during a mid-stroke change of direction.
const OPEN := preload("res://resources/meshes/glider_skin/solar_panel_open.res")
const CATCH := 0.89

var material: ShaderMaterial
## Metres of bow and travelling ripple at full wind.
var bow_amplitude := 0.082
var ripple_amplitude := 0.036
var _panel: MeshInstance3D
var _folding: Mesh
var _pressure := 0.0
var _speed := 0.0
var _phase := 0.0


func _init(panel: MeshInstance3D, film: ShaderMaterial) -> void:
	_panel = panel
	_folding = panel.mesh
	material = film
	material.set_shader_parameter(&"sail_wind", Vector3.ZERO)


func _set_mesh(mesh: Mesh) -> void:
	if _panel.mesh != mesh:
		_panel.mesh = mesh
		_panel.set_surface_override_material(0, material)


func reset() -> void:
	if _panel.mesh != OPEN:
		return
	_pressure = 0.0
	_speed = 0.0
	_set_mesh(_folding)
	material.set_shader_parameter(&"sail_wind", Vector3.ZERO)


func advance(delta: float, airflow: Vector3, extension: float) -> void:
	if extension <= CATCH:
		reset()
		return
	_set_mesh(OPEN)
	# The film can fill from either side. The lag lets the curved surface
	# relax and refill on the opposite side when the rider changes tack.
	var dt := clampf(delta, 0.0, 0.1)
	var load := airflow.dot(_panel.global_basis.z.normalized())
	var steps := maxi(1, ceili(dt * 120.0))
	var h := dt / steps
	for i in steps:
		_speed += ((load - _pressure) * 290.0 - 22.0 * _speed) * h
		_pressure = clampf(_pressure + h * _speed, -1.0, 1.0)

	var strength := airflow.length()
	_phase += dt * (5.0 + 13.0 * strength)
	var tension := smoothstep(CATCH, 1.0, extension)
	var bow := bow_amplitude * _pressure * tension
	var ripple := ripple_amplitude * strength * tension
	material.set_shader_parameter(&"sail_wind", Vector3(bow, ripple, _phase))
