extends Node

const GameSettingsScript := preload("res://scripts/game/game_settings.gd")


var _filter := ColorRect.new()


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
	RenderingServer.global_shader_parameter_set("still_menus", GameSettingsScript.preferences.get("reduced", false))
	var mode: int = GameSettingsScript.preferences.get("filter",0)
	_filter.visible = mode > 0
	_filter.material.set_shader_parameter("mode",mode)
