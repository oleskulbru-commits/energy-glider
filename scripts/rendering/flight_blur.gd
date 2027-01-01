extends Node

## The game camera supplies motion. The existing scene pass applies it before
## the HUD and optical overlays, including when lens effects are turned off.
const VelocityField := preload("res://scripts/rendering/flight_velocity.gd")
const EXPOSURE_SEC := 1.0 / 120.0

@onready var _rig: PlayerRig = $"../GameWorld/PlayerRig"
@onready var _camera := _rig.get_follow_camera()
@onready var _board := _rig.get_glider()

var _field: VelocityField
var _original: Compositor
var _compositor: Compositor
var _pass: ShaderMaterial
var _without_lens: ShaderMaterial
var _texture: Texture2DRD
var _last_view: Transform3D
var _continuous := false


func _ready() -> void:
	set_process(false)
	get_viewport().size_changed.connect(_cut)


func configure(lens: ShaderMaterial) -> ShaderMaterial:
	var active: bool = GameSettings.preferences.get("motion_blur", false) and not GameSettings.preferences.get("reduced", false) \
			and RenderingServer.get_rendering_device() != null
	if not active:
		_stop()
		return lens
	if not lens and not _without_lens:
		_without_lens = ShaderMaterial.new()
		_without_lens.shader = preload("res://shaders/taa_sharpen.gdshader")
	var target := lens if lens else _without_lens
	if target != _pass:
		_unbind()
		_pass = target
		_pass.set_shader_parameter(&"blur_shutter", 0.0)
		_pass.set_shader_parameter(&"flight_velocity", _texture)
	if not _field:
		_field = VelocityField.new()
		_field.available.connect(_bind)
		_original = _camera.compositor
		_compositor = Compositor.new()
		var effects: Array[CompositorEffect] = []
		if _original:
			effects.append_array(_original.compositor_effects)
		effects.append(_field)
		_compositor.compositor_effects = effects
		_camera.compositor = _compositor
		set_process(true)
	return _pass


func _bind(texture: Texture2DRD) -> void:
	_texture = texture
	_pass.set_shader_parameter(&"flight_velocity", texture)


func _cut() -> void:
	_continuous = false
	if _pass:
		_pass.set_shader_parameter(&"blur_shutter", 0.0)


func _unbind() -> void:
	_cut()
	if _pass:
		_pass.set_shader_parameter(&"flight_velocity", null)
		_pass = null


func _stop() -> void:
	set_process(false)
	if not _field:
		return
	_unbind()
	_texture = null
	_field.available.disconnect(_bind)
	if is_instance_valid(_camera) and _camera.compositor == _compositor:
		_camera.compositor = _original
	_original = null
	_compositor = null
	_field = null


func _exit_tree() -> void:
	_stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_cut()


func _process(delta: float) -> void:
	if not _texture or not _camera.current or _board.freeze \
			or not _board.is_piloted() or _board.is_run_ended():
		_cut()
		return
	var view := _camera.get_camera_transform()
	var shutter := 0.0
	# Ignore cuts and long stalls. A fixed exposure time keeps the same streak
	# length at 60 and 120 fps without accumulating colour from past frames.
	if _continuous and delta > 0.0 and delta < 0.1 and view.origin.distance_squared_to(_last_view.origin) < 64.0 \
			and view.basis.z.dot(_last_view.basis.z) > 0.85:
		shutter = minf(EXPOSURE_SEC / delta, 1.0)
	_pass.set_shader_parameter(&"blur_shutter", shutter)
	_last_view = view
	_continuous = true
