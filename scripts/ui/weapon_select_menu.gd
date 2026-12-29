class_name WeaponSelectMenu
extends CanvasLayer

signal launch_requested
signal back_requested
var staging := false

## Paused start / Try Again pick: one of the available weapons.

const BOLD := preload("res://assets/fonts/Rajdhani-Bold.ttf")
const MEDIUM := preload("res://assets/fonts/Rajdhani-Medium.ttf")
const GOLD := Color("ffcf78")
const FAMILIES := [UpgradeCatalog.FAMILY_RIFLE, UpgradeCatalog.FAMILY_LASER,
	UpgradeCatalog.FAMILY_TESLA, UpgradeCatalog.FAMILY_ROCKET, UpgradeCatalog.FAMILY_SHOTGUN]
const DAMAGE := [AutoRifle.DAMAGE, AutoLaser.DAMAGE, AutoTesla.DAMAGE, AutoRocket.DAMAGE, AutoShotgun.DAMAGE]
const RANGE_M := [AutoRifle.RANGE_M, AutoLaser.RANGE_M, AutoTesla.RANGE_M, AutoRocket.RANGE_M, AutoShotgun.RANGE_M]
const ACCENTS := [Color("75d9ff"), Color("ff8399"), Color("c6a0ff"), Color("ffad70"), Color("72e6c7")]
const TRAITS := ["Guided rounds", "Continuous beam", "Stuns for 1 s", "Homing missiles", "Wide spread"]
const PauseMenuScript = preload("res://scripts/ui/pause_menu.gd")
const Pad := preload("res://scripts/input/controller_input.gd")

@export var show_god_mode := true
## Streaming playtests wait for the checkpoint before accepting a loadout.
@export var open_on_ready := true

@onready var _menu_audio := $"/root/MenuAudio" as MenuAudioPlayer
@onready var _root: Control = %Root
@onready var _overlay_dim: ColorRect = _root.get_node("Dim") as ColorRect
@onready var _overlay_center: CenterContainer = _root.get_node("Center") as CenterContainer
@onready var _main_panel: PanelContainer = %MainPanel
@onready var _rifle_button: Button = %RifleButton
@onready var _laser_button: Button = %LaserButton
@onready var _tesla_button: Button = %TeslaButton
@onready var _rocket_button: Button = %RocketButton
@onready var _shotgun_button: Button = %ShotgunButton
@onready var _start_button: Button = %StartButton
@onready var _god_mode_button: Button = %GodModeButton
@onready var _god_mode_menu: GodModeMenu = %GodModeMenu

@onready var _buttons: Array[Button] = [_rifle_button, _laser_button, _tesla_button, _rocket_button, _shotgun_button]
var _elapsed := 0.0
var _icons: Array[Texture2D] = []
var _state: RunUpgradeState
var _rig: PlayerRig
var _selected: StringName = &""


func _ready() -> void:
	add_to_group("weapon_select_menu")
	add_to_group(&"input_prompts")
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 21
	visible = false
	_root.visible = false
	set_process(false)
	for i in _buttons.size():
		var button := _buttons[i]
		_menu_audio.watch(button)
		button.pressed.connect(_on_weapon_pressed.bind(FAMILIES[i]))
		button.draw.connect(_draw_card.bind(button, i))
		for key in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
			button.add_theme_stylebox_override(key, StyleBoxEmpty.new())
		for key in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
			button.add_theme_color_override(key, Color.TRANSPARENT)
	_style_start()
	preload("res://scripts/ui/controller_hints.gd").new().mount(_root, _main_panel, _rifle_button)
	# The staged picker calls _on_start_pressed again after loading the world.
	# Only the player's press should arm the weapon audibly.
	_menu_audio.watch(_start_button, &"equip")
	_menu_audio.watch(%BackButton)
	preload("res://scripts/ui/menu_style.gd").style(%BackButton)
	%BackButton.pressed.connect(_go_back)
	_start_button.pressed.connect(_on_start_pressed)
	if show_god_mode:
		_menu_audio.watch(_god_mode_button, &"open")
		_god_mode_button.pressed.connect(_on_god_mode_pressed)
		if _god_mode_menu != null:
			_god_mode_menu.back_requested.connect(_on_god_mode_back)
			_god_mode_menu.started.connect(_on_god_mode_started)
	else:
		_god_mode_button.visible = false
		if _god_mode_menu != null:
			_god_mode_menu.visible = false
	update_input_prompts()
	for id in [UpgradeCatalog.ID_UNLOCK_RIFLE, UpgradeCatalog.ID_UNLOCK_LASER,
			UpgradeCatalog.ID_UNLOCK_TESLA, UpgradeCatalog.ID_UNLOCK_ROCKET, UpgradeCatalog.ID_UNLOCK_SHOTGUN]:
		_icons.append(UpgradeCatalog.icon_for(id))
	if staging:
		_god_mode_menu.wait_for_world = true
		_god_mode_menu.start_requested.connect(launch_requested.emit)
	else:
		call_deferred("_bind_and_open")


func update_input_prompts() -> void:
	# The cards are much taller than the action row. Automatic focus otherwise
	# jumps diagonally back to a card when moving between the bottom buttons.
	var pad := Pad.device >= 0
	_start_button.focus_neighbor_left = _start_button.get_path_to(%BackButton) if pad else NodePath()
	_start_button.focus_neighbor_right = _start_button.get_path_to(_god_mode_button) if pad and show_god_mode else NodePath()
	%BackButton.focus_neighbor_right = %BackButton.get_path_to(_start_button) if pad else NodePath()
	_god_mode_button.focus_neighbor_left = _god_mode_button.get_path_to(_start_button) if pad else NodePath()
	for i in _buttons.size():
		var below := _start_button
		if _selected == &"":
			below = _god_mode_button if i >= 3 and show_god_mode else %BackButton
		_buttons[i].focus_neighbor_bottom = _buttons[i].get_path_to(below) if pad else NodePath()
	var chosen := FAMILIES.find(_selected)
	_start_button.focus_neighbor_top = _start_button.get_path_to(_buttons[chosen]) if pad and chosen >= 0 else NodePath()


func _input(event: InputEvent) -> void:
	if visible and layer == 21 and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _god_mode_menu.visible:
			_god_mode_menu._on_back_pressed()
		else:
			_go_back()


func _go_back() -> void:
	_menu_audio.play(&"back")
	if staging:
		back_requested.emit()
		return
	var director := get_tree().get_first_node_in_group("eon_director") as EonDirector
	if director:
		director.request_main_menu()


func warm_up() -> void:
	# Render once behind the opaque main menu to prepare UI pipelines.
	layer = -1
	_root.show()
	show()
	await RenderingServer.frame_post_draw
	if layer == -1:
		hide()
		_root.hide()


func _bind_and_open() -> void:
	bind_world()
	if open_on_ready:
		open()


func bind_world() -> void:
	_state = get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	var health := get_tree().get_first_node_in_group("player_health") as PlayerHealth
	if health != null:
		_rig = health.get_parent() as PlayerRig
	if show_god_mode and _god_mode_menu != null:
		_god_mode_menu.bind_state(_state)
	var director := get_tree().get_first_node_in_group("eon_director") as EonDirector
	if director != null and director.has_signal("attempt_started"):
		if not director.attempt_started.is_connected(_on_attempt_started):
			director.attempt_started.connect(_on_attempt_started)


func launch() -> void:
	set_process_input(true)
	staging = false
	_god_mode_menu.wait_for_world = false
	if _god_mode_menu.visible:
		_god_mode_menu._on_start_pressed()
	else:
		_on_start_pressed()


func _on_attempt_started() -> void:
	open()


func is_open() -> bool:
	return visible


func open() -> void:
	layer = 21
	if _state != null and (
		_state.has_rifle or _state.has_laser or _state.has_tesla or _state.has_rocket or _state.has_shotgun
	):
		return
	_elapsed = 0.0
	set_process(true)
	_process(0.0)
	_selected = &""
	_refresh()
	visible = true
	_root.visible = true
	get_tree().paused = true
	var viewport := get_viewport()
	if viewport != null:
		viewport.gui_disable_input = false
	if _rig != null:
		_rig.release_look_mouse()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _refresh() -> void:
	for button in _buttons:
		button.queue_redraw()
	_start_button.disabled = _selected == &""
	if Pad.device >= 0:
		update_input_prompts()


func _on_weapon_pressed(family: StringName) -> void:
	if _selected != family:
		_menu_audio.play(&"select")
	_elapsed = maxf(_elapsed, 0.8)
	_selected = family
	_refresh()
	if Pad.device >= 0:
		_start_button.grab_focus()


func _on_start_pressed() -> void:
	if _selected == &"":
		return
	if staging:
		launch_requested.emit()
		return
	if _state != null:
		_state.grant_starter(_selected)
	_close()


func _on_god_mode_pressed() -> void:
	if _main_panel != null:
		_main_panel.visible = false
	_set_weapon_overlay_input_blocked(true)
	if _god_mode_menu != null:
		_god_mode_menu.open()


func _on_god_mode_back() -> void:
	_set_weapon_overlay_input_blocked(false)
	if _main_panel != null:
		_main_panel.visible = true
		if Pad.device >= 0:
			_god_mode_button.grab_focus()


func _on_god_mode_started() -> void:
	_close()


func _close() -> void:
	set_process(false)
	_set_weapon_overlay_input_blocked(false)
	if _god_mode_menu != null:
		_god_mode_menu.close()
	if _main_panel != null:
		_main_panel.visible = true
	visible = false
	_root.visible = false
	get_tree().paused = false
	if _rig != null and PauseMenuScript.should_capture_look_after_unpause(get_tree()):
		_rig.capture_look_mouse()
	get_tree().call_group("gameplay_music", "start_run_music")


func _set_weapon_overlay_input_blocked(blocked: bool) -> void:
	var filter := Control.MOUSE_FILTER_IGNORE if blocked else Control.MOUSE_FILTER_STOP
	if _overlay_dim != null:
		_overlay_dim.mouse_filter = filter
	if _overlay_center != null:
		_overlay_center.mouse_filter = filter


func _style_start() -> void:
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color("192435") if state == "disabled" else GOLD
		box.border_color = Color("576379") if state == "disabled" else Color("fff2bd")
		box.set_border_width_all(2)
		box.set_corner_radius_all(10)
		if state == "hover" or state == "focus":
			box.bg_color = Color("ffe5a7")
		_start_button.add_theme_stylebox_override(state, box)
	for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		_start_button.add_theme_color_override(key, Color("191525"))
	_start_button.add_theme_color_override("font_disabled_color", Color("96a7bf"))
	_start_button.add_theme_font_override("font", BOLD)


func _process(delta: float) -> void:
	var still: bool = GameSettings.preferences.get("reduced",false)
	_elapsed = 1.0 if still else _elapsed + delta
	if not _main_panel.visible:
		return
	%FrameArt.animate(_elapsed)
	for i in _buttons.size():
		var button := _buttons[i]
		var intro := smoothstep(0.0, 0.24, _elapsed - i * 0.06)
		button.modulate.a = intro
		var lift := -9.0 if not still and (button.is_hovered() or button.has_focus()) else 0.0
		button.position.y = lerpf(button.position.y, lift, 1.0 - exp(-22 * delta)) if intro >= 1 else (1 - intro) * 20
		if _selected == FAMILIES[i]:
			button.queue_redraw()


func _draw_card(button: Button, i: int) -> void:
	var chosen: bool = _selected == FAMILIES[i]
	var active := button.has_focus() or button.is_hovered()
	var accent: Color = GOLD if chosen else ACCENTS[i]
	var edge := PackedVector2Array([Vector2(26,2), Vector2(244,2), Vector2(268,26),
		Vector2(268,388), Vector2(244,412), Vector2(26,412), Vector2(2,388), Vector2(2,26)])
	var base := Color("101a2d")
	var top := base.lerp(accent, 0.30 if active or chosen else 0.15)
	button.draw_polygon(edge, PackedColorArray([top,top,top,base,base,base,base,top]))
	edge.append(edge[0])
	if chosen:
		button.draw_polyline(edge, Color(GOLD, 0.18 + 0.09 * sin(_elapsed * 4)), 12, true)
	button.draw_polyline(edge, Color(accent, 1.0 if active or chosen else 0.62), 4 if chosen else 2, true)
	button.draw_string(BOLD, Vector2(0,44), button.text, HORIZONTAL_ALIGNMENT_CENTER, 270, 30, Color.WHITE)
	button.draw_texture_rect(_icons[i], Rect2(43,61,184,184), false, Color.WHITE.lerp(accent, 0.48))
	button.draw_string(MEDIUM, Vector2(0,282), TRAITS[i], HORIZONTAL_ALIGNMENT_CENTER, 270, 25, accent)
	button.draw_line(Vector2(22,302), Vector2(248,302), Color(accent, 0.45), 1.5)
	var stats := ["%d" % DAMAGE[i], "%d m" % RANGE_M[i]]
	var labels := ["DMG / TICK" if i == 1 else "DAMAGE", "RANGE"]
	for j in 2:
		var x := 5 + 130 * j
		button.draw_string(MEDIUM, Vector2(x,337), labels[j], HORIZONTAL_ALIGNMENT_CENTER, 130, 20, Color("afc1d7"))
		button.draw_string(BOLD, Vector2(x,377), stats[j], HORIZONTAL_ALIGNMENT_CENTER, 130, 34, Color.WHITE)
	if chosen:
		button.draw_colored_polygon(PackedVector2Array([Vector2(119,400),Vector2(151,400),Vector2(135,416)]), GOLD)
