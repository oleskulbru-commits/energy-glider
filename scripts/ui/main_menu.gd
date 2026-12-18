extends Control

const GAME_SCENE := "res://scenes/main.tscn"
const VestigeBankScript := preload("res://scripts/game/vestige_bank.gd")
const GameSettingsScript := preload("res://scripts/game/game_settings.gd")
const GLOW_PAD_SCALE := 0.06
const GLOW_FADE_TIME := 0.22
const MENU_THEME_DELAY := 2.0
const MENU_THEME_FADE_TIME := 1.0

@export var play_hover_texture: Texture2D
@export var small_hover_texture: Texture2D

var vestiges: int = 0

@onready var _buttons_box: VBoxContainer = %Buttons
@onready var _play_button: TextureButton = %PlayButton
@onready var _unlocks_button: TextureButton = %UnlocksButton
@onready var _options_button: TextureButton = %OptionsButton
@onready var _quit_button: TextureButton = %QuitButton
@onready var _hover_glow: TextureRect = %HoverGlow
@onready var _vestiges: HBoxContainer = %Vestiges
@onready var _vestiges_label: Label = %VestigesLabel
@onready var _menu_theme: AudioStreamPlayer = %MenuTheme
const UI := preload("res://scripts/ui/menu_style.gd")
var _options := preload("res://scripts/ui/options_panel.gd").new()
var _brand := Control.new()
var _wordmark := FontVariation.new()
var _time := 0.0
var _archive_open := false

var _buttons: Array[TextureButton] = []
var _hovered_button: TextureButton
var _glow_tween: Tween
var _theme_fade_tween: Tween
var _starting_game := false


func _ready() -> void:
	GameSettingsScript.apply()
	_cover_window()
	get_tree().root.size_changed.connect(_cover_window)
	_buttons = [_play_button, _unlocks_button, _options_button, _quit_button]
	add_child(_brand)
	_wordmark.base_font = UI.BODY
	_wordmark.spacing_glyph = 11
	_brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_brand.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_brand.draw.connect(_paint_brand)
	add_child(_options)
	_options.dismissed.connect(_close_options)
	_vestiges.draw.connect(_paint_balance)
	$Background.material = ShaderMaterial.new()
	$Background.material.shader = preload("res://shaders/menu_haze.gdshader")
	if not GameSettings.preferences.get("reduced",false):
		_buttons_box.modulate.a = 0.0
		create_tween().tween_property(_buttons_box,"modulate:a",1.0,0.6)
	vestiges = VestigeBankScript.get_total()
	_vestiges_label.text = str(vestiges)
	_play_button.pressed.connect(_on_play_pressed)
	_unlocks_button.pressed.connect(_on_unlocks_pressed)
	_options_button.pressed.connect(_on_options_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	for button in _buttons:
		button.focus_entered.connect(_on_button_focused.bind(button))
		button.mouse_entered.connect(_on_button_mouse_entered.bind(button))
		button.mouse_exited.connect(_on_button_mouse_exited.bind(button))
	_hover_glow.modulate.a = 0.0
	_hover_glow.visible = false
	resized.connect(_place_glow_if_hovered)
	_play_menu_theme()
	call_deferred("_focus_play")


func _exit_tree() -> void:
	var tree := get_tree()
	if tree != null and tree.root.size_changed.is_connected(_cover_window):
		tree.root.size_changed.disconnect(_cover_window)
	var window := get_window()
	if window != null:
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP


func _cover_window() -> void:
	var window := get_window()
	if window == null:
		return
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND


func _on_play_pressed() -> void:
	if _starting_game or _options.visible:
		return
	_starting_game = true
	_play_button.disabled = true
	if _theme_fade_tween != null and _theme_fade_tween.is_valid():
		_theme_fade_tween.kill()
	var from_volume := db_to_linear(_menu_theme.volume_db)
	if not _menu_theme.playing or from_volume <= 0.001:
		_start_game()
		return
	_theme_fade_tween = create_tween()
	_theme_fade_tween.tween_method(_set_theme_linear_volume, from_volume, 0.0, MENU_THEME_FADE_TIME)
	_theme_fade_tween.tween_callback(_start_game)


func _set_theme_linear_volume(linear: float) -> void:
	_menu_theme.volume_db = linear_to_db(maxf(linear, 0.0001))


func _start_game() -> void:
	_menu_theme.stop()
	get_tree().change_scene_to_file(GAME_SCENE)


func _on_unlocks_pressed() -> void:
	_open_options(true)


func _on_options_pressed() -> void:
	_open_options(false)


func _open_options(archive: bool) -> void:
	if _starting_game:
		return
	_hovered_button = null
	_fade_glow(0.0)
	_buttons_box.hide()
	_brand.hide()
	_vestiges.hide()
	$Background.material.set_shader_parameter("dimmed",true)
	_archive_open = archive
	_options.open(archive)


func _close_options() -> void:
	$Background.material.set_shader_parameter("dimmed",false)
	_buttons_box.show()
	_brand.show()
	_vestiges.show()
	(_unlocks_button if _archive_open else _options_button).grab_focus()


func _on_quit_pressed() -> void:
	if _starting_game:
		return
	get_tree().quit()


func _play_menu_theme() -> void:
	var theme := _menu_theme.stream as AudioStreamMP3
	if theme != null:
		theme.loop = true
	_set_theme_linear_volume(0.0)
	_theme_fade_tween = create_tween()
	_theme_fade_tween.tween_interval(MENU_THEME_DELAY)
	_theme_fade_tween.tween_callback(_begin_menu_theme)
	_theme_fade_tween.tween_method(_set_theme_linear_volume, 0.0, 1.0, MENU_THEME_FADE_TIME)


func _begin_menu_theme() -> void:
	if _starting_game or _menu_theme.playing:
		return
	_menu_theme.play()


func _focus_play() -> void:
	_play_button.grab_focus()


func _on_button_focused(button: TextureButton) -> void:
	if _buttons_box.visible:
		_place_glow(button)
		_fade_glow(1.0)


func _on_button_mouse_entered(button: TextureButton) -> void:
	_hovered_button = button
	button.grab_focus()
	_place_glow(button)
	_fade_glow(1.0)


func _on_button_mouse_exited(button: TextureButton) -> void:
	if _hovered_button != button:
		return
	_hovered_button = null
	call_deferred("_fade_out_if_idle")


func _fade_out_if_idle() -> void:
	if _hovered_button != null:
		return
	_fade_glow(0.0)


func _place_glow_if_hovered() -> void:
	if _hovered_button != null:
		_place_glow(_hovered_button)


func _place_glow(button: TextureButton) -> void:
	var texture := small_hover_texture if button != _play_button else play_hover_texture
	if texture != null:
		_hover_glow.texture = texture
	var rect := button.get_global_rect()
	var pad := rect.size * GLOW_PAD_SCALE
	_hover_glow.global_position = rect.position - pad
	_hover_glow.size = rect.size + pad * 2.0


func _fade_glow(target_alpha: float) -> void:
	if _glow_tween != null and _glow_tween.is_valid():
		_glow_tween.kill()
	var current := _hover_glow.modulate.a
	if is_equal_approx(current, target_alpha):
		_hover_glow.visible = target_alpha > 0.0
		return
	_hover_glow.visible = true
	var duration := GLOW_FADE_TIME * absf(target_alpha - current)
	_glow_tween = create_tween()
	_glow_tween.tween_property(_hover_glow, "modulate:a", target_alpha, duration)
	if target_alpha <= 0.0:
		_glow_tween.tween_callback(_hide_glow_if_clear)


func _hide_glow_if_clear() -> void:
	if _hover_glow.modulate.a <= 0.001 and _hovered_button == null:
		_hover_glow.visible = false


func _process(delta: float) -> void:
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	$Background.material.set_shader_parameter("motion", not reduced)
	if _brand.visible and not reduced:
		_time += delta
		_brand.queue_redraw()


func _paint_balance() -> void:
	var width := _vestiges_label.size.x + 165
	var bounds := Rect2(_vestiges.size.x - width, 0, width, _vestiges.size.y)
	_vestiges.draw_style_box(UI.box(Color("10192dda"), UI.GOLD), bounds.grow_individual(0, 8, 14, 8))


func _paint_brand() -> void:
	var pos := Vector2(89, _buttons_box.size.y * 0.5 - 354)
	var title := ProjectSettings.get_setting("application/config/name","Energy Glider") as String
	title = title.replace("_"," ").to_upper()
	_brand.draw_string(_wordmark,pos + Vector2(1,3),title,HORIZONTAL_ALIGNMENT_LEFT,-1,84,Color("231910b0"))
	_brand.draw_string(_wordmark,pos,title,HORIZONTAL_ALIGNMENT_LEFT,-1,84,Color("fff0c4"))
	_brand.draw_line(pos + Vector2(0,28),pos + Vector2(660,28),Color("ffe399"),3,true)
	for button in _buttons:
		if button.has_focus() and not GameSettings.preferences.get("reduced",false):
			var rect := button.get_global_rect()
			var shine := fmod(_time,3.0)/3.0
			var point := rect.position + Vector2(rect.size.x * (0.14 + 0.72 * shine), 10)
			_brand.draw_line(point - Vector2(14,0), point + Vector2(14,0), Color(UI.GOLD,sin(PI*shine)),3,true)
	var version: String = ProjectSettings.get_setting("application/config/version","")
	_brand.draw_string(UI.BOLD,Vector2(70,size.y-40),"BUILD  " + (version if version != "" else "DEV"),HORIZONTAL_ALIGNMENT_LEFT,-1,24,Color("fff0ce"))
	if GameSettings.preferences.get("reduced",false):
		return
	var phase := fmod(_time, 5.0) / 5.0
	_brand.draw_circle(pos + Vector2(660*phase,28),5,Color.WHITE)
	for i in 75:
		var t := fmod(_time * (0.04 + i%5 * 0.008) + i*0.618,1.0)
		var point := Vector2(fmod(i * 419.0 + t * 330, size.x),size.y * (1.0 - 0.55*t))
		_brand.draw_circle(point,1.2 + i%3,Color(UI.GOLD,0.68*sin(t*PI)))
