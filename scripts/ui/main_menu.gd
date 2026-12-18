extends Control

const GAME_SCENE := "res://scenes/main.tscn"
const VestigeBankScript := preload("res://scripts/game/vestige_bank.gd")
const GameSettingsScript := preload("res://scripts/game/game_settings.gd")
const MENU_THEME_DELAY := 2.0
const MENU_THEME_FADE_TIME := 1.0


var vestiges: int = 0

@onready var _buttons_box: VBoxContainer = %Buttons
@onready var _play_button: TextureButton = %PlayButton
@onready var _unlocks_button: TextureButton = %UnlocksButton
@onready var _options_button: TextureButton = %OptionsButton
@onready var _quit_button: TextureButton = %QuitButton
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
var _theme_fade_tween: Tween
var _starting_game := false
var _caption := FontVariation.new()
var _strength := [0.0,0.0,0.0,0.0]
var _age := [1.0,1.0,1.0,1.0]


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
	_caption.base_font = UI.BODY
	_caption.spacing_glyph = 8
	for i in _buttons.size():
		var b := _buttons[i]
		b.mouse_entered.connect(b.grab_focus)
		b.mouse_exited.connect(b.release_focus)
		b.focus_entered.connect(_ignite.bind(i))
		b.draw.connect(_draw_action.bind(b,i))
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


func _ignite(i: int) -> void:
	_age[i] = 0.0


func _draw_action(b: TextureButton, i: int) -> void:
	var t: float = _strength[i]
	var still: bool = GameSettings.preferences.get("reduced",false)
	var motion := 0.0 if still else t
	var y := b.size.y * 0.5
	var end := b.size.x - 46 + motion * 38
	var edge := Color("c29a69").lerp(Color("ffe8a3"),t)
	var rim := PackedVector2Array([Vector2(8,y),Vector2(57,y-49),Vector2(end-49,y-49),
		Vector2(end,y),Vector2(end-49,y+49),Vector2(57,y+49)])
	var left := Color("101927f2").lerp(Color("152d3b"),t)
	var right := Color("261e19e8").lerp(Color("764217"),t)
	b.draw_polygon(rim,PackedColorArray([left,left,right,right,right,left]))
	rim.append(rim[0])
	b.draw_polyline(rim,Color("20160d"),6,true)
	b.draw_polyline(rim,edge,2+t,true)
	var center := Vector2(98,y)
	b.draw_arc(center,23,0,TAU,48,edge,2,true)
	b.draw_circle(center,5+t*3,edge)
	for half in [0,1]:
		var angle: float = half * PI + (0.0 if still else _age[i]*1.8)
		b.draw_arc(center,34,angle,angle+1.85,28,Color(edge,t),3,true)
	var text_pos := Vector2(173+motion*13,y+15)
	b.draw_string(_caption,text_pos,["PLAY","UNLOCKS","OPTIONS","QUIT"][i],HORIZONTAL_ALIGNMENT_LEFT,-1,46,Color("fff0cd"))
	var x := end - 72 + motion * 6 * sin(_time*4)
	for k in 2:
		var p := Vector2(x-19*k,y)
		b.draw_polyline(PackedVector2Array([p-Vector2(14,15),p,p+Vector2(-14,15)]),Color(edge,1.0 if k==0 else t*0.6),3,true)
	if not still and _age[i] < 0.68:
		var progress: float = _age[i]/0.68
		var tip := lerpf(65,end-65,progress)
		var shine := Color(1,0.94,0.71,sin(progress*PI)*t)
		for h in [-47,47]:
			b.draw_line(Vector2(tip-35,y+h),Vector2(tip+35,y+h),shine,4,true)
		b.draw_colored_polygon(PackedVector2Array([Vector2(tip-52,y+46),Vector2(tip-10,y-46),
			Vector2(tip+26,y-46),Vector2(tip-16,y+46)]),Color(shine,shine.a*0.13))


func _process(delta: float) -> void:
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	for i in _buttons.size():
		var b := _buttons[i]
		var target := 1.0 if b.has_focus() else 0.0
		_age[i] += delta
		_strength[i] = target if reduced else move_toward(_strength[i],target,delta*5.5)
		b.queue_redraw()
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
