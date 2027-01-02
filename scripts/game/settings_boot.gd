extends Node

const GameSettingsScript := preload("res://scripts/game/game_settings.gd")


var _filter := ColorRect.new()


func _enter_tree() -> void:
	# Opt in on the glider only. Keep the HUD, streamed world and combat
	# effects on their existing update paths.
	get_tree().root.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _ready() -> void:
	GameSettingsScript.apply()
	GameSettingsScript.load_preferences()
	add_to_group("preferences_listener")
	var layer := CanvasLayer.new()
	layer.layer = 120
	add_child(layer)
	layer.add_child(_filter)
	_filter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_filter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_filter.material = ShaderMaterial.new()
	_filter.material.shader = preload("res://shaders/accessibility.gdshader")
	apply_preferences()


func apply_preferences() -> void:
	# Both the title and the staged game use the same directional shadow filter.
	var native := GameSettingsScript.render_quality() >= GameSettingsScript.NATIVE_UNFILTERED
	RenderingServer.directional_soft_shadow_filter_set_quality(
			RenderingServer.SHADOW_QUALITY_SOFT_HIGH if native else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	RenderingServer.global_shader_parameter_set("still_menus", GameSettingsScript.preferences.get("reduced", false))
	var mode: int = GameSettingsScript.preferences.get("filter",0)
	_filter.visible = mode > 0
	_filter.material.set_shader_parameter("mode",mode)
