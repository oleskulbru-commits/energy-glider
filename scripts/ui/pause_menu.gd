class_name PauseMenu
extends CanvasLayer

const UI := preload("res://scripts/ui/menu_style.gd")
const Pad := preload("res://scripts/input/controller_input.gd")
@onready var _menu_audio := $"/root/MenuAudio" as MenuAudioPlayer
@onready var _options := preload("res://scripts/ui/options_panel.gd").new()
@onready var _guide := preload("res://scripts/ui/controls_guide.gd").new()
var _controls_button: Button
var _guide_from_pause := false
var _report: VBoxContainer
var _report_scroll: ScrollContainer
var _layout: PanelContainer
var _restart: Button
var _options_button: Button
const FADE_SEC := 0.5

@onready var _root: Control = %Root
@onready var _dim: ColorRect = %Dim
@onready var _center: Control = %Center
@onready var _resume_button: Button = %ResumeButton
@onready var _main_menu_button: Button = %MainMenuButton

var _rig: PlayerRig
var _fade_dir := 0
var _amount := 0.0
var _dim_color := Color(0.02, 0.02, 0.03, 0.72)
var _music_fade: AudioEffectAmplify
var _holding_music := false


func _ready() -> void:
	add_to_group("pause_menu")
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 22
	visible = false
	_root.visible = false
	_center.visible = false
	_dim_color = _dim.color
	var blur := ShaderMaterial.new()
	blur.shader = preload("res://shaders/pause_blur.gdshader")
	_dim.material = blur
	_dim.color = Color(_dim_color.r, _dim_color.g, _dim_color.b, 0.0)
	# Eve ducks this bus's fader. Keep the pause envelope independent of it.
	var bus := AudioServer.get_bus_index(&"MusicUnderDialogue")
	if bus >= 0 and AudioServer.get_bus_effect_count(bus) > 0:
		_music_fade = AudioServer.get_bus_effect(bus, 0) as AudioEffectAmplify
	_build_layout()
	preload("res://scripts/ui/controller_hints.gd").new().mount(_root, _layout, _resume_button, true, _report_scroll)
	_resume_button.pressed.connect(_on_resume_pressed)
	_main_menu_button.pressed.connect(_on_main_menu_pressed)


func _exit_tree() -> void:
	if _amount > 0.0 and _music_fade != null:
		_music_fade.volume_db = 0.0


func _process(delta: float) -> void:
	if _fade_dir == 0:
		return
	_amount = clampf(_amount + _fade_dir * delta / FADE_SEC, 0.0, 1.0)
	_apply_amount(_amount)
	if _fade_dir > 0 and _amount >= 1.0:
		_complete_pause()
	elif _fade_dir < 0 and _amount <= 0.0:
		_complete_resume()


func is_open() -> bool:
	return _center.visible


func is_fading() -> bool:
	return _fade_dir != 0


static func find_menu(tree: SceneTree) -> PauseMenu:
	if tree == null:
		return null
	for node in tree.get_nodes_in_group("pause_menu"):
		return node as PauseMenu
	return null


static func can_open_pause(tree: SceneTree, glider: GliderPlayer) -> bool:
	if glider != null and glider.is_run_ended():
		return false
	var weapon := tree.get_first_node_in_group("weapon_select_menu") as WeaponSelectMenu
	if weapon != null and weapon.is_open():
		return false
	var upgrade := tree.get_first_node_in_group("upgrade_tower_menu") as UpgradeTowerMenu
	if upgrade != null and upgrade.is_open():
		return false
	return true


static func should_capture_look_after_unpause(tree: SceneTree) -> bool:
	var pause := find_menu(tree)
	return pause == null or not pause.is_open()


func toggle_for_rig(rig: PlayerRig) -> void:
	if is_open() or _fade_dir > 0:
		close()
		return
	if _fade_dir < 0:
		open(rig if rig != null else _rig)
		return
	if rig == null:
		return
	var glider := rig.get_glider()
	if not can_open_pause(get_tree(), glider):
		return
	open(rig)


func open(rig: PlayerRig) -> void:
	if is_open():
		return
	_menu_audio.play(&"pause")
	if rig != null:
		_rig = rig
	_restart.text = "RESTART RUN"
	_populate_report()
	_fade_dir = 1
	visible = true
	_root.visible = true
	_center.visible = true
	_resume_button.grab_focus()
	# Keep the theme playing until the fade finishes.
	_hold_music(true)
	get_tree().paused = true
	var viewport := get_viewport()
	if viewport != null:
		viewport.gui_disable_input = false
	if _rig != null:
		_rig.release_look_mouse()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func show_controls(use_controller := Pad.device >= 0) -> bool:
	if _options.visible:
		return false
	if _guide.visible:
		close()
		return true
	_guide_from_pause = is_open()
	if not _guide_from_pause:
		var rig := _find_player_rig()
		if get_tree().paused or rig == null or not can_open_pause(get_tree(), rig.get_glider()):
			return false
		open(rig)
	_restart.text = "RESTART RUN"
	_layout.hide()
	_guide.open(use_controller)
	return true


func close() -> void:
	if _options.visible:
		_options.dismiss()
		return
	if _guide.visible:
		_guide.hide()
		_layout.show()
		if _guide_from_pause:
			_menu_audio.play(&"back")
			_controls_button.grab_focus()
			return
	if _fade_dir < 0:
		return
	if not is_open() and _fade_dir == 0 and _amount <= 0.0:
		return
	_menu_audio.play(&"resume")
	_center.visible = false
	_fade_dir = -1
	# Unpause before releasing the music hold, so the stream does not click off.
	get_tree().paused = false
	_hold_music(false)
	if _rig != null and should_capture_look_after_unpause(get_tree()):
		_rig.capture_look_mouse()


func _complete_pause() -> void:
	_fade_dir = 0
	_apply_amount(1.0)
	_hold_music(false)


func _complete_resume() -> void:
	_fade_dir = 0
	_apply_amount(0.0)
	_hold_music(false)
	visible = false
	_root.visible = false
	_center.visible = false
	_rig = null


func _apply_amount(amount: float) -> void:
	_dim.color = Color(_dim_color.r, _dim_color.g, _dim_color.b, _dim_color.a * amount)
	_dim.material.set_shader_parameter("fade",amount)
	if _music_fade != null:
		_music_fade.volume_db = linear_to_db(maxf(1.0 - amount, 0.0001))


func _hold_music(hold: bool) -> void:
	if _holding_music == hold:
		return
	_holding_music = hold
	var tree := get_tree()
	if tree == null:
		return
	tree.call_group("gameplay_music", "set_audible_while_paused", hold)
	var boss := tree.get_first_node_in_group("boss_director")
	if boss != null and boss.has_method("set_audible_while_paused"):
		boss.set_audible_while_paused(hold)


func _input(event: InputEvent) -> void:
	if _options.visible:
		return
	if event.is_action_pressed(&"show_controls"):
		# Rebinding the shortcut to a click or Accept must leave menus usable.
		if is_open() and (event.is_action_pressed(&"ui_accept") or
				(event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT)):
			return
		if show_controls(event is InputEventJoypadButton):
			get_viewport().set_input_as_handled()
		return
	if _guide.visible and _guide.handle_navigation(event):
		get_viewport().set_input_as_handled()
		return
	if not _is_pause_key(event):
		return
	if is_open() or _fade_dir > 0:
		close()
		get_viewport().set_input_as_handled()
		return
	if _fade_dir < 0:
		open(_rig if _rig != null else _find_player_rig())
		get_viewport().set_input_as_handled()
		return
	var rig := _find_player_rig()
	if rig == null:
		return
	if not can_open_pause(get_tree(), rig.get_glider()):
		return
	open(rig)
	get_viewport().set_input_as_handled()


func _is_pause_key(event: InputEvent) -> bool:
	if event is InputEventJoypadButton:
		return event.is_action_pressed("pause_game") or (is_open() and event.is_action_pressed("ui_cancel"))
	return event.is_action_pressed("pause_game") or event.is_action_pressed("ui_cancel")


func _find_player_rig() -> PlayerRig:
	var health := get_tree().get_first_node_in_group("player_health") as PlayerHealth
	if health != null:
		return health.get_parent() as PlayerRig
	return null


func _on_resume_pressed() -> void:
	close()


func _on_main_menu_pressed() -> void:
	_menu_audio.play(&"back")
	_fade_dir = 0
	_apply_amount(0.0)
	_hold_music(false)
	var tree := get_tree()
	if tree == null:
		return
	tree.paused = false
	var director := tree.get_first_node_in_group("eon_director")
	if director != null and director.has_method("request_main_menu"):
		director.request_main_menu()


func _build_layout() -> void:
	var nav := _center.get_node("VBox") as VBoxContainer
	_layout = UI.panel(_center,Vector2(1490,790))
	var split := UI.row(_layout,58)
	nav.reparent(split)
	nav.custom_minimum_size.x = 370
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	var title := nav.get_node("PauseLabel") as Label
	title.text = "PAUSED"
	title.add_theme_font_override("font", UI.TITLE)
	title.add_theme_font_size_override("font_size", 55)
	title.add_theme_color_override("font_color", UI.GOLD)
	_resume_button.size_flags_horizontal = Control.SIZE_FILL
	_main_menu_button.size_flags_horizontal = Control.SIZE_FILL
	for b in [_resume_button, _main_menu_button]:
		b.custom_minimum_size.y = 68
		UI.style(b, b == _resume_button)
		_menu_audio.watch(b)
	_resume_button.text = "RESUME"
	_main_menu_button.text = "MAIN MENU"
	_options_button = UI.button(nav,"OPTIONS",_open_options)
	_controls_button = UI.button(nav, "CONTROLS", show_controls)
	_restart = UI.button(nav,"RESTART RUN",_restart_run)
	_menu_audio.watch(_options_button)
	_menu_audio.watch(_controls_button)
	_menu_audio.watch(_restart)
	nav.move_child(_main_menu_button,-1)
	var details := UI.stack(split,18)
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UI.label(details,"EXPEDITION",38,UI.GOLD)
	_report_scroll = ScrollContainer.new()
	_report_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_report_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	details.add_child(_report_scroll)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override("margin_right", 18)
	_report_scroll.add_child(inset)
	_report = UI.stack(inset,12)
	_report.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_center.add_child(_options)
	_options.dismissed.connect(_return_to_pause)
	_center.add_child(_guide)
	_guide.dismissed.connect(close)


func _open_options() -> void:
	_restart.text = "RESTART RUN"
	_layout.hide()
	_options.open()


func _return_to_pause() -> void:
	_layout.show()
	_options_button.grab_focus()


func _restart_run() -> void:
	if _restart.text != "CONFIRM RESTART":
		_menu_audio.play(&"select")
		_restart.text = "CONFIRM RESTART"
		return
	var director := get_tree().get_first_node_in_group("eon_director") as EonDirector
	if director != null:
		_menu_audio.play(&"confirm")
		_fade_dir = 0
		# In-place restarts keep this canvas above the next loadout screen.
		_complete_resume()
		get_tree().paused = false
		director.request_restart()


func _populate_report() -> void:
	for child in _report.get_children():
		_report.remove_child(child)
		child.queue_free()
	_report_scroll.scroll_vertical = 0
	var tree := get_tree()
	var terrain := tree.get_first_node_in_group("terrain_manager") as TerrainManager
	var director := tree.get_first_node_in_group("eon_director") as EonDirector
	var state := tree.get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	var wallet := tree.get_first_node_in_group("vestige_wallet") as VestigeWallet
	var health := tree.get_first_node_in_group("player_health") as PlayerHealth
	var x := _rig.get_tracking_position().x if _rig != null else 0.0
	var origin := terrain.run_origin.x if terrain != null else 0.0
	var metrics := UI.row(_report,20)
	var values := [
		["WEST",MathUtil.format_distance_m(maxf(0, origin-x))],
		["STAGE",str(LevelLayout.level_at_world_x(x,origin)) + " / " + str(LevelLayout.segment_count())],
		["INTEGRITY",str(director.integrity if director else 0) + "%"],
		["VESTIGE",str(wallet.balance if wallet else 0)]]
	for item in values:
		var col := UI.stack(metrics,2)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UI.label(col,item[0],22,UI.ICE)
		UI.label(col,item[1],34)
	if health != null:
		var vital := UI.row(_report)
		UI.label(vital,"HULL    %d / %d HP" % [health.get_current(),health.get_max()],24,UI.ICE)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.value = health.get_ratio()
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_theme_stylebox_override("background", UI.box(Color("263753"),Color("263753"),7))
		bar.add_theme_stylebox_override("fill", UI.box(Color("5cb5de"),UI.ICE,7))
		vital.add_child(bar)
	if director != null:
		UI.label(_report,director.get_objective_text(),25,UI.ICE)
	UI.label(_report,"WEAPONS",28,UI.GOLD)
	if state == null or state.owned_weapon_count() == 0:
		UI.label(_report,"No weapons equipped")
	else:
		for id in state.owned_weapon_ids():
			var family := StringName(id)
			var level := state.weapon_level(family)
			var line := UI.row(_report)
			_add_icon(line,UpgradeCatalog.icon_for_weapon_level(family,level),62)
			var name_label := UI.label(line,UpgradeCatalog.display_name(UpgradeCatalog.unlock_id_for(family)),28)
			name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			UI.label(line,"LV %d" % level,25,UI.ICE)
			UI.label(line,"+%d%% damage     %d%% crit" % [roundi(state.damage_bonus_for(family)*100),roundi(minf(1,state.crit_chance_for(family))*100)],24)
	_add_permanent_rewards(state)
	UI.label(_report,"UPGRADES",28,UI.GOLD)
	var entries: Array = state.death_upgrade_summary() if state else []
	if entries.is_empty():
		UI.label(_report,"No upgrades collected yet.",25,UI.ICE)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation",40)
	_report.add_child(grid)
	for entry in entries:
		var line := UI.row(grid)
		_add_icon(line,entry.icon,42)
		UI.label(line,entry.label,24)


func _add_permanent_rewards(state: RunUpgradeState) -> void:
	if state == null or state.permanent_bonuses.is_empty():
		return
	var grid: GridContainer
	for id in state.permanent_reward_ids():
		var total := state.permanent_bonuses[id]
		if grid == null:
			UI.label(_report, "PERMANENT RUN REWARDS", 28, UI.GOLD)
			grid = GridContainer.new()
			grid.columns = 2
			grid.add_theme_constant_override("h_separation", 40)
			_report.add_child(grid)
		var line := UI.row(grid, 12)
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_add_icon(line, state.keep_going_rewards.icon_for(id), 42)
		var title := UI.label(line, String(id).capitalize(), 24)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		UI.label(line, "+%d%%" % total, 24, UI.ICE)


func _add_icon(parent: Control, texture: Texture2D, side: int) -> void:
	var icon := TextureRect.new()
	icon.texture = texture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.custom_minimum_size = Vector2(side,side)
	parent.add_child(icon)
