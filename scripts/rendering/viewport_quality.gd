extends RefCounted

## Shared by the gameplay viewport and the live title scene. Preserve each
## scene's authored anti-aliasing when switching back to a scaled preset.
const SCALES := [0.6, 0.8, 1.0]

var native := false
var _view: SubViewport
var _msaa: Viewport.MSAA
var _screen_aa: Viewport.ScreenSpaceAA
var _taa: bool
var _sharpen := CanvasLayer.new()
var _pass_rect := ColorRect.new()
var _sharpen_only := ShaderMaterial.new()


func _init(view: SubViewport) -> void:
	_view = view
	_msaa = view.msaa_3d
	_screen_aa = view.screen_space_aa
	_taa = view.use_taa
	# Draw after the 3D resolve, before the HUD, menus and damage overlays.
	_sharpen.name = "TaaSharpen"
	_sharpen.layer = -100
	_sharpen.visible = false
	_pass_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pass_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sharpen_only.shader = preload("res://shaders/taa_sharpen.gdshader")
	_pass_rect.material = _sharpen_only
	_sharpen.add_child(_pass_rect)
	view.add_child(_sharpen)


func apply(lens: ShaderMaterial = null) -> void:
	var level := GameSettings.render_quality()
	native = level >= GameSettings.NATIVE_UNFILTERED
	_view.scaling_3d_scale = 1.0 if native else SCALES[level]
	_view.use_taa = (level == GameSettings.NATIVE_TAA) if native else _taa
	_view.msaa_3d = Viewport.MSAA_DISABLED if native else _msaa
	_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED if native else _screen_aa
	# Both operations sample the same resolved scene. Never copy it a second time for the lens.
	var sharpen: bool = level == GameSettings.NATIVE_TAA and GameSettings.preferences.get("taa_sharpen", true)
	if lens:
		lens.set_shader_parameter(&"sharpen", sharpen)
	_pass_rect.material = lens if lens else _sharpen_only
	_sharpen.visible = sharpen or lens != null


func output_size(display: Viewport) -> Vector2:
	var extent := display.get_visible_rect().size
	if native:
		# One render pixel per output pixel, excluding any letterbox bars.
		extent *= display.get_stretch_transform().get_scale()
	return extent.round()
