extends SubViewportContainer

@export var pixel_scale := 3
var staged_behind_menu := false

@onready var _sub_viewport: SubViewport = $SubViewport
# Keep each scene's original presentation when leaving the native modes.
@onready var _presentation := material
@onready var _msaa := _sub_viewport.msaa_3d
@onready var _screen_aa := _sub_viewport.screen_space_aa
@onready var _taa := _sub_viewport.use_taa

var _native := false


func _ready() -> void:
	add_to_group("preferences_listener")
	var window := get_window()
	# The main menu restores KEEP on exit, after weapon selection fades out.
	if window != null and not staged_behind_menu:
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = TEXTURE_FILTER_NEAREST
	stretch = true
	stretch_shrink = maxi(pixel_scale, 1)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_sub_viewport.process_mode = Node.PROCESS_MODE_ALWAYS
	_sub_viewport.handle_input_locally = false
	_sub_viewport.gui_disable_input = false
	_sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_sub_viewport.transparent_bg = false
	get_viewport().size_changed.connect(_resize_native)
	apply_preferences()
	_resize_native.call_deferred()


func _resize_native() -> void:
	if not _native:
		return
	# The container normally follows the 1920 x 1080 design canvas. Allocate
	# one render pixel per output pixel, excluding any letterbox bars.
	var logical := get_viewport_rect().size
	var output := (logical * get_viewport().get_stretch_transform().get_scale()).round()
	if output.x < 1.0 or output.y < 1.0:
		return
	size = output
	scale = logical / output
	# Keep HUD layout, camera projections and mouse input in canvas coordinates.
	_sub_viewport.size_2d_override = Vector2i(logical.round())


func apply_preferences() -> void:
	var level := clampi(GameSettings.preferences.get("quality", 2), 0, GameSettings.NATIVE_TAA)
	var native := level >= GameSettings.NATIVE_UNFILTERED
	_sub_viewport.scaling_3d_scale = 1.0 if native else [0.6, 0.8, 1.0][level]
	# Switching between native modes only changes temporal AA.
	_sub_viewport.use_taa = (level == GameSettings.NATIVE_TAA) if native else _taa
	if _native == native:
		return
	_native = native
	material = null if native else _presentation
	_sub_viewport.msaa_3d = Viewport.MSAA_DISABLED if native else _msaa
	_sub_viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if native else _screen_aa
	_sub_viewport.size_2d_override_stretch = native
	stretch_shrink = 1 if native else maxi(pixel_scale, 1)
	if native:
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		_resize_native()
	else:
		_sub_viewport.size_2d_override = Vector2i.ZERO
		scale = Vector2.ONE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
