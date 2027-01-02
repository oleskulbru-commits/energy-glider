extends Control

const PICKER := preload("res://scenes/ui/weapon_select_menu.tscn")
var _picker: WeaponSelectMenu
var _queued := false
var _loaded := false
var _bar: ProgressBar
var _world: Node
var _loading_time := 0.0
var _game: SubViewportContainer
var _staging_game: Node
var _reveal: Tween
var _world_loader := Thread.new()
var _sunset_loader := Thread.new()

const GAME_SCENE := "res://scenes/main.tscn"
const SUNSET_SCENE := "res://scenes/ui/menu_sunset.tscn"
const BeginPrompt := preload("res://scripts/ui/menu_begin_prompt.gd")
const INTRO_SEEN := &"main_menu_intro_seen"
const ORBIT_SECONDS := 3.4
const INTRO_LOAD_TIMEOUT := 6.0
# Match the live title before its first frame and while menu motion is reduced.
# The portraits have extra room on both sides for ultrawide windows.
const PORTRAIT_STILLS := {
	GameSettings.SkyStyle.FAILED_TERRAFORMING: "res://assets/ui/main_menu/portrait.webp",
	GameSettings.SkyStyle.MARS_V2: "res://assets/ui/main_menu/portrait_mars_v2.webp",
	GameSettings.SkyStyle.MARS: "res://assets/ui/main_menu/portrait_mars.webp",
	GameSettings.SkyStyle.CLASSIC: "res://assets/ui/main_menu/portrait_classic.webp",
}
const SUNSET_STILLS := {
	GameSettings.SkyStyle.FAILED_TERRAFORMING: "res://assets/ui/main_menu/sunset.webp",
	GameSettings.SkyStyle.MARS_V2: "res://assets/ui/main_menu/sunset_mars_v2.webp",
	GameSettings.SkyStyle.MARS: "res://assets/ui/main_menu/sunset_mars.webp",
	GameSettings.SkyStyle.CLASSIC: "res://assets/ui/main_menu/sunset_classic.webp",
}
const ViewportQuality := preload("res://scripts/rendering/viewport_quality.gd")
const VestigeBankScript := preload("res://scripts/game/vestige_bank.gd")
const GameSettingsScript := preload("res://scripts/game/game_settings.gd")
const MENU_THEME_DELAY := 2.0
const MENU_THEME_FADE_TIME := 1.0
const ACTION_ART_SIZE := Vector2(760, 126)
const TITLE_SIZE := 60


var vestiges: int = 0

@onready var _menu_audio := $"/root/MenuAudio" as MenuAudioPlayer
@onready var _buttons_box: VBoxContainer = %Buttons
@onready var _play_button: TextureButton = %PlayButton
@onready var _unlocks_button: TextureButton = %UnlocksButton
@onready var _options_button: TextureButton = %OptionsButton
@onready var _quit_button: TextureButton = %QuitButton
@onready var _vestiges: HBoxContainer = %Vestiges
@onready var _vestiges_label: Label = %VestigesLabel
@onready var _menu_theme: AudioStreamPlayer = %MenuTheme
@onready var _ambience := $MarsAmbience
const UI := preload("res://scripts/ui/menu_style.gd")
var _options := preload("res://scripts/ui/options_panel.gd").new()
var _brand := Control.new()
var _wordmark := FontVariation.new()
var _time := 0.0
var _archive_open := false
var _sunset: SubViewport
var _sunset_quality: ViewportQuality
var _sunset_requested := false
var _sunset_failed := false
var _sunset_mix := 0.0
var _intro: BeginPrompt
var _intro_wait := 0.0
var _orbit_time := 0.0

var _buttons: Array[TextureButton] = []
var _theme_fade_tween: Tween
var _starting_game := false
var _caption := FontVariation.new()
var _strength := [0.0,0.0,0.0,0.0]
var _age := [1.0,1.0,1.0,1.0]


func _enter_tree() -> void:
	# Apply saved mute and volume before the ambience starts in its _ready().
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameSettingsScript.apply()


func _ready() -> void:
	_cover_window()
	get_viewport().size_changed.connect(_cover_window)
	_buttons = [_play_button, _unlocks_button, _options_button, _quit_button]
	add_child(_brand)
	move_child(_brand, $Background.get_index() + 1)
	_wordmark.base_font = UI.BODY
	_wordmark.spacing_glyph = 8
	_brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_brand.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_brand.draw.connect(_paint_brand)
	add_child(_options)
	_options.dismissed.connect(_close_options)
	_vestiges.draw.connect(_paint_balance)
	$Background.material = ShaderMaterial.new()
	$Background.material.shader = preload("res://shaders/menu_haze.gdshader")
	add_to_group(&"preferences_listener")
	if DisplayServer.get_name() != "headless" and not get_tree().has_meta(INTRO_SEEN):
		_show_intro()
	elif not GameSettings.preferences.get("reduced",false):
		_buttons_box.modulate.a = 0.0
		create_tween().tween_property(_buttons_box,"modulate:a",1.0,0.6)
	apply_preferences()
	vestiges = VestigeBankScript.get_total()
	_vestiges_label.text = str(vestiges)
	_play_button.pressed.connect(_on_play_pressed)
	_unlocks_button.pressed.connect(_on_unlocks_pressed)
	_options_button.pressed.connect(_on_options_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	preload("res://scripts/ui/controller_hints.gd").new().mount(self, _buttons_box, _play_button, false)
	_caption.base_font = UI.BODY
	_caption.spacing_glyph = 8
	for i in _buttons.size():
		var b := _buttons[i]
		_menu_audio.watch(b)
		b.mouse_entered.connect(b.grab_focus)
		b.mouse_exited.connect(b.release_focus)
		b.focus_entered.connect(_ignite.bind(i))
		b.draw.connect(_draw_action.bind(b,i))
	_play_menu_theme()
	if not _intro:
		call_deferred("_focus_play")
	_picker = PICKER.instantiate()
	_picker.staging = true
	_picker.launch_requested.connect(_queue_start)
	_picker.back_requested.connect(_back_to_main)
	add_child(_picker)
	if DisplayServer.get_name() != "headless":
		_picker.warm_up()


func _exit_tree() -> void:
	for loader: Thread in [_sunset_loader, _world_loader]:
		if loader.is_started():
			loader.wait_to_finish()
	if _staging_game != null:
		_staging_game.free()
	var display := get_viewport()
	if display != null and display.size_changed.is_connected(_cover_window):
		display.size_changed.disconnect(_cover_window)
	var window := get_window()
	if window != null:
		window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP


func _cover_window() -> void:
	var window := get_window()
	if window == null:
		return
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	if _sunset != null:
		_resize_sunset()


func _resize_sunset() -> void:
	var extent := _sunset_quality.output_size(get_viewport())
	if extent.x <= 0.0 or extent.y <= 0.0:
		return
	_sunset.size = Vector2i(extent)


func _show_intro() -> void:
	_cover_game()
	_intro = BeginPrompt.new()
	_intro.pressed.connect(_begin_orbit)
	add_child(_intro)


func _begin_orbit() -> void:
	_menu_audio.play(&"confirm")
	_intro.dismiss()


func _update_intro(delta: float, reduced: bool) -> void:
	if not _intro.disabled:
		return
	if reduced or _sunset_failed:
		_finish_intro(false)
		return
	# An early press counts, but wait for the moving portrait to replace
	# the loading still. A stalled 3D load must never lock out Play.
	if _sunset_mix < 1.0:
		_intro_wait += delta
		if _intro_wait >= INTRO_LOAD_TIMEOUT:
			_finish_intro(false)
		return
	_orbit_time += delta
	_sunset.set_intro_progress(_orbit_time / ORBIT_SECONDS)
	if _orbit_time >= ORBIT_SECONDS:
		_finish_intro(true)


func _finish_intro(animate: bool) -> void:
	# The tree survives returning from a run. Never persist this across launches.
	get_tree().set_meta(INTRO_SEEN, true)
	_intro.queue_free()
	_intro = null
	if _sunset and not animate:
		_sunset.set_intro_progress(1.0)
	_set_still()
	var fade := create_tween().set_parallel() if animate else null
	for control: Control in [_brand, _buttons_box, _vestiges]:
		control.show()
		if fade:
			control.modulate.a = 0.0
			fade.tween_property(control, "modulate:a", 1.0, 0.45)
	_focus_play()


func _set_still() -> void:
	var still: String = (PORTRAIT_STILLS if _intro else SUNSET_STILLS)[GameSettings.sky_style()]
	if $Background.texture.resource_path != still:
		$Background.texture = load(still)


func apply_preferences() -> void:
	_set_still()
	if _sunset == null:
		return
	_sunset_quality.apply(_sunset.configure_lens())
	$Background.material.set_shader_parameter("dither_sunset", not _sunset_quality.native)
	_resize_sunset()


func _load_sunset() -> void:
	# Present the still and interactive buttons first. Even if the 3D resources
	# fail to load, the title screen and Play remain usable.
	_sunset_requested = true
	await RenderingServer.frame_post_draw
	var packed := await _load_scene(_sunset_loader, SUNSET_SCENE)
	if packed == null:
		_sunset_failed = true
		return
	# Play may already have been pressed. Wait for Back rather than building
	# a hidden 3D scene alongside the loading game.
	while _starting_game or GameSettings.preferences.get("reduced", false):
		await get_tree().process_frame
	_attach_sunset(packed.instantiate() as SubViewport)


func _attach_sunset(scene: SubViewport) -> void:
	_sunset = scene
	if _intro:
		_sunset.set_intro_progress(0.0)
	_sunset_quality = ViewportQuality.new(_sunset)
	apply_preferences()
	add_child(_sunset)
	$Background.material.set_shader_parameter("sunset", _sunset.get_texture())


func _update_sunset(delta: float, reduced: bool) -> void:
	if not _sunset_requested and not _starting_game and not reduced and DisplayServer.get_name() != "headless":
		_load_sunset()
	if _sunset == null:
		return
	var running := not reduced and not _starting_game
	if running != _sunset.is_processing():
		_sunset.set_running(running)
	var previous := _sunset_mix
	if reduced:
		_sunset_mix = 0.0
	elif running and _sunset.has_frame:
		# A long dissolve gives the moving mast a double edge in close-up.
		_sunset_mix = move_toward(_sunset_mix, 1.0, delta * (6.0 if _intro else 2.0))
	if previous != _sunset_mix:
		$Background.material.set_shader_parameter("live_mix", _sunset_mix)


func _on_play_pressed() -> void:
	if _intro or _starting_game or _options.visible:
		return
	_menu_audio.play(&"confirm")
	_starting_game = true
	_play_button.disabled = true
	for b in _buttons:
		b.disabled = true
	if _game != null:
		_game.show()
		_game.get_node("SubViewport").render_target_update_mode = SubViewport.UPDATE_ALWAYS
		_cover_game()
	_picker.open()
	_picker._rifle_button.grab_focus()
	_picker._root.modulate.a = 0.12
	if GameSettings.preferences.get("reduced",false):
		_picker._root.modulate.a = 1.0
	else:
		_reveal = create_tween()
		_reveal.tween_property(_picker._root,"modulate:a",1.0,0.18)
	if _bar != null:
		return
	_bar = ProgressBar.new()
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.show_percentage = false
	_bar.max_value = 1.0
	_bar.step = 0.001
	_bar.add_theme_stylebox_override("background", UI.box(Color("182235"), Color.TRANSPARENT))
	_bar.add_theme_stylebox_override("fill", UI.box(UI.GOLD, UI.GOLD))
	_picker._root.add_child(_bar)
	_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_bar.offset_top = -6
	_bar.value = 0.02
	await get_tree().process_frame
	_load_world()


func _back_to_main() -> void:
	if _queued or not _starting_game:
		return
	_starting_game = false
	if _reveal != null:
		_reveal.kill()
	_picker._root.modulate.a = 1.0
	_picker.hide()
	_picker.set_process(false)
	if _game != null:
		_game.hide()
		if _loaded:
			_game.get_node("SubViewport").render_target_update_mode = SubViewport.UPDATE_DISABLED
	_buttons_box.show()
	_brand.show()
	_vestiges.show()
	for b in _buttons:
		b.disabled = false
	_play_button.grab_focus()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _cover_game() -> void:
	_buttons_box.hide()
	_brand.hide()
	_vestiges.hide()


func _load_scene(loader: Thread, path: String) -> PackedScene:
	# In Godot 4.7 the shared threaded loader leaves RefCounteds behind
	# for these scenes. Join each load before instantiating it on the main thread.
	if loader.start(func(): return load(path)) != OK:
		return null
	while loader.is_alive():
		await get_tree().process_frame
		if not is_inside_tree():
			return null
	return loader.wait_to_finish() as PackedScene


func _load_world() -> void:
	_bar.indeterminate = true
	var packed := await _load_scene(_world_loader, GAME_SCENE)
	if not is_inside_tree():
		return
	_bar.indeterminate = false
	if packed == null:
		_load_failed()
		return
	_bar.value = 0.66
	await get_tree().process_frame
	var game := packed.instantiate()
	if game == null:
		_load_failed()
		return
	_staging_game = game
	_world = game.get_node("SubViewport/GameWorld")
	# The menu's wind and sand will keep playing into the run.
	_world.get_node("MarsAmbience").free()
	# Reuse the live menu, including any unconfirmed God Mode edits.
	_world.get_node("WeaponSelectMenu").free()
	var terrain := _world.get_node("TerrainManager")
	_bar.indeterminate = true
	await terrain.stage_launch(_world_loader, get_tree())
	if not is_inside_tree():
		return
	_bar.indeterminate = false
	_bar.value = 0.74
	await get_tree().process_frame
	while _picker._root.modulate.a < 1.0:
		await get_tree().process_frame
	_game = game
	_staging_game = null
	game.staged_behind_menu = true
	if _starting_game:
		_cover_game()
	else:
		game.hide()
	var tree := get_tree()
	tree.root.add_child(game)
	tree.current_scene = game
	_picker.bind_world()
	var pause := PauseMenu.find_menu(tree)
	if pause:
		pause.set_process_input(false)
	var director := tree.get_first_node_in_group("eon_director") as EonDirector
	var viewport := game.get_node("SubViewport") as SubViewport
	viewport.gui_disable_input = true
	var deadline := Time.get_ticks_msec() + 60000
	while not director.startup_complete or terrain.launch_progress() < 1.0:
		if Time.get_ticks_msec() > deadline:
			push_error("World startup timed out")
			tree.paused = false
			tree.change_scene_to_file(scene_file_path)
			queue_free()
			return
		_bar.value = 0.76 + 0.22 * terrain.launch_progress()
		await tree.process_frame
	# Build the shields and draw the flight instruments once under the loadout.
	# Both normally wait for the first unpaused frame. Keep the simulation paused.
	_world.get_node("BonusTowerGarrison").reset_camps()
	_world.get_node("PlayerRig/GliderHUD")._process(0.0)
	_bar.value = 1.0
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
	_loaded = true
	if not _starting_game:
		viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_bar.hide()
	if _queued:
		_finish_launch()


func _queue_start() -> void:
	if _queued:
		return
	_queued = true
	_picker.set_process_input(false)
	_picker._root.process_mode = Node.PROCESS_MODE_DISABLED
	_picker._god_mode_menu.process_mode = Node.PROCESS_MODE_DISABLED
	if _loaded:
		_finish_launch()


func _finish_launch() -> void:
	# Back is no longer available. Release the title's 3D world behind the
	# opaque loadout so its teardown doesn't compete with the first input.
	if _sunset != null:
		$Background.material.set_shader_parameter("sunset", null)
		_sunset.queue_free()
		_sunset = null
		_sunset_quality = null
	await get_tree().process_frame
	if not GameSettings.preferences.get("reduced",false):
		await create_tween().tween_property(_picker._root,"modulate:a",0.0,0.25).finished
	_bar.queue_free()
	_picker.reparent(_world,false)
	_picker._root.modulate.a = 1.0
	_picker._root.process_mode = Node.PROCESS_MODE_INHERIT
	_picker._god_mode_menu.process_mode = Node.PROCESS_MODE_INHERIT
	_picker._start_button.text = "START RUN"
	_picker._god_mode_menu._start_button.text = "START RUN"
	_picker.get_viewport().gui_disable_input = false
	var pause := PauseMenu.find_menu(get_tree())
	if pause:
		pause.set_process_input(true)
	# Carry the one-shot through loading, including a launch during its intro.
	if _menu_theme.playing or _theme_fade_tween.is_running():
		var music := _world.get_node("GameplayMusic") as GameplayMusic
		music.continue_menu_theme(_menu_theme, _theme_fade_tween)
	_picker.launch()
	_ambience.reparent(_world, false)
	_ambience.bind_world()
	queue_free()


func _load_failed() -> void:
	push_error("Could not load " + GAME_SCENE)
	get_tree().paused = false
	get_tree().reload_current_scene()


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
	_menu_theme.volume_linear = 0.0
	# Bind the delay and fade to the audio player so they survive the menu.
	_theme_fade_tween = _menu_theme.create_tween()
	_theme_fade_tween.tween_interval(MENU_THEME_DELAY)
	_theme_fade_tween.tween_callback(_menu_theme.play)
	_theme_fade_tween.tween_property(_menu_theme, "volume_linear", 1.0, MENU_THEME_FADE_TIME)
	_theme_fade_tween.parallel().tween_method(_ambience.mix_under_theme, 0.0, 1.0, MENU_THEME_FADE_TIME)


func _focus_play() -> void:
	_play_button.grab_focus()


func _ignite(i: int) -> void:
	_age[i] = 0.0


func _draw_action(b: TextureButton, i: int) -> void:
	# Fit the animated artwork to the button's actual hit area.
	b.draw_set_transform(Vector2.ZERO, 0.0, b.size / ACTION_ART_SIZE)
	var t: float = _strength[i]
	var still: bool = GameSettings.preferences.get("reduced",false)
	var motion := 0.0 if still else t
	var y := ACTION_ART_SIZE.y * 0.5
	var end := ACTION_ART_SIZE.x - 46 + motion * 38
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
	_update_sunset(delta, reduced)
	if _intro:
		_update_intro(delta, reduced)
		return
	if _starting_game:
		if _queued and not _loaded:
			_loading_time += delta
			var b := _picker._god_mode_menu._start_button if _picker._god_mode_menu.visible else _picker._start_button
			b.text = "LOADING" + ".".repeat(1 + int(_loading_time * 3) % 3)
		return
	for i in _buttons.size():
		var b := _buttons[i]
		var target := 1.0 if b.has_focus() else 0.0
		_age[i] += delta
		_strength[i] = target if reduced else move_toward(_strength[i],target,delta*5.5)
		b.queue_redraw()
	if _brand.visible and not reduced:
		_time += delta
		_brand.queue_redraw()


func _paint_balance() -> void:
	var bounds := Rect2(Vector2.ZERO, _vestiges.size)
	_vestiges.draw_style_box(UI.box(Color("10192dda"), UI.GOLD), bounds.grow_individual(16, 8, 12, 8))


func _paint_brand() -> void:
	var pos := _buttons_box.position + Vector2(10, -64)
	var rule_width := _buttons_box.size.x - 52.0
	var rule_start := pos + Vector2(0, 21)
	var title := ProjectSettings.get_setting("application/config/name","Energy Glider") as String
	title = title.replace("_"," ").to_upper()
	_brand.draw_string_outline(_wordmark,pos,title,HORIZONTAL_ALIGNMENT_LEFT,-1,TITLE_SIZE,3,Color("391c24ef"))
	_brand.draw_string(_wordmark,pos,title,HORIZONTAL_ALIGNMENT_LEFT,-1,TITLE_SIZE,Color("fff0c4"))
	_brand.draw_line(rule_start,rule_start + Vector2(rule_width,0),Color("391c2490"),4,true)
	_brand.draw_line(rule_start,rule_start + Vector2(rule_width,0),Color("ffe399"),2,true)
	var version: String = ProjectSettings.get_setting("application/config/version","")
	_brand.draw_string(UI.BOLD,Vector2(pos.x,size.y-40),"BUILD  " + (version if version != "" else "DEV"),HORIZONTAL_ALIGNMENT_LEFT,-1,22,Color("fff0ce"))
	if GameSettings.preferences.get("reduced",false):
		return
	var phase := fmod(_time, 5.0) / 5.0
	_brand.draw_circle(rule_start + Vector2(rule_width*phase,0),3.5,Color.WHITE)
