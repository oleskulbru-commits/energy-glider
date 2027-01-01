extends SubViewportContainer

const ViewportQuality := preload("res://scripts/rendering/viewport_quality.gd")

@export var pixel_scale := 3
var staged_behind_menu := false

@onready var _sub_viewport: SubViewport = $SubViewport
@onready var _quality := ViewportQuality.new(_sub_viewport)
@onready var _presentation := material
@onready var _lens := _sub_viewport.get_node_or_null("FlightLens")
@onready var _blur := _sub_viewport.get_node_or_null("FlightBlur")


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
	if not _quality.native:
		return
	var logical := get_viewport_rect().size
	var output := _quality.output_size(get_viewport())
	if output.x < 1.0 or output.y < 1.0:
		return
	size = output
	scale = logical / output
	# Keep HUD layout, camera projections and mouse input in canvas coordinates.
	_sub_viewport.size_2d_override = Vector2i(logical.round())


func apply_preferences() -> void:
	var was_native := _quality.native
	var lens: ShaderMaterial = _lens.configure() if _lens else null
	_quality.apply(_blur.configure(lens) if _blur else lens)
	var native := _quality.native
	if was_native == native:
		return
	material = null if native else _presentation
	_sub_viewport.size_2d_override_stretch = native
	stretch_shrink = 1 if native else maxi(pixel_scale, 1)
	if native:
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		_resize_native()
	else:
		_sub_viewport.size_2d_override = Vector2i.ZERO
		scale = Vector2.ONE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
