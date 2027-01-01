class_name GodModeMenu
extends Control

signal back_requested
signal started
signal start_requested
var wait_for_world := false

const BOLD := preload("res://assets/fonts/Rajdhani-Bold.ttf")
const STAT_NAMES := {
	&"projectile": "Extra projectiles", &"attack_speed": "Attack speed", &"damage": "Damage",
	&"projectile_speed": "Projectile speed", &"glider_speed": "Glider speed", &"glide": "Glide",
	&"steering": "Steering", &"hp_regen": "HP regen / 3 s", &"health": "Max HP", &"luck": "Luck",
	&"momentum_retention": "Momentum retention", &"crit": "Crit chance", &"duration": "Duration",
	&"pushback": "Pushback", &"bounce": "Bounce", &"range": "Range",
}
const SUPPORT := [&"glider_speed", &"glide", &"steering", &"hp_regen", &"health", &"luck", &"momentum_retention", &"duration"]
var _elapsed := 0.0
const MAX_WEAPONS := UpgradeCatalog.MAX_OWNED_WEAPONS
const CAUSEWAY_START := LevelRunGenerator.SEGMENT_COUNT + 1
const PERSONALITY_START := CAUSEWAY_START+24
const SECOND_PERSONALITY_START := PERSONALITY_START+6
const THIRD_PERSONALITY_START := SECOND_PERSONALITY_START+6
const CausewayPlan := preload("res://scripts/world/causeway_plan.gd")

@onready var _menu_audio := $"/root/MenuAudio" as MenuAudioPlayer
@onready var _weapon_rows: VBoxContainer = %WeaponRows
@onready var _upgrade_rows: VBoxContainer = %UpgradeRows
@onready var _start_button: Button = %StartButton
@onready var _tower_picker: OptionButton = %TowerPicker

var _state: RunUpgradeState
var _weapon_checks: Dictionary = {}
var _upgrade_rows_by_family: Dictionary = {}


func _ready() -> void:
	z_index = 10
	_style_action(_start_button, true)
	_style_action(%BackButton, false)
	_style_action(_tower_picker, false)
	_tower_picker.add_item("NORMAL START", 0)
	_tower_picker.add_item("LEVEL 5 - CAUSEWAY I", CAUSEWAY_START)
	for i in CausewayPlan.PERSONALITIES.size():
		_tower_picker.add_item("L5 - "+CausewayPlan.PERSONALITIES[i].to_upper(),PERSONALITY_START+i)
	_tower_picker.add_item("L5 - BOWL CHAIN", CAUSEWAY_START+7)
	_tower_picker.add_item("L5 - BOWL DETOUR", CAUSEWAY_START+8)
	_tower_picker.add_item("L5 - BOWL CONNECTOR", CAUSEWAY_START+9)
	_tower_picker.add_item("LEVEL 6 - CAUSEWAY II", CAUSEWAY_START+5)
	for i in CausewayPlan.PERSONALITIES.size():
		_tower_picker.add_item("L6 - "+CausewayPlan.PERSONALITIES[i].to_upper(),SECOND_PERSONALITY_START+i)
	for i in 8:
		var style: String = preload("res://scripts/world/causeway_half_pipe.gd").NAMES[i%4]
		_tower_picker.add_item("L6 - HALF PIPE %s %d" % [style,1+floori(i/4.0)],CAUSEWAY_START+10+i)
	_tower_picker.add_item("L6 - BROKEN ARCH",CAUSEWAY_START+18)
	_tower_picker.add_item("L6 - OFFSET ARCH",CAUSEWAY_START+19)
	_tower_picker.add_item("L6 - WESTBOUND ARCH",CAUSEWAY_START+22)
	_tower_picker.add_item("L6 - DIAGONAL ARCH",CAUSEWAY_START+23)
	_tower_picker.add_item("L6 - FALLING RIM PILLAR",CAUSEWAY_START+20)
	_tower_picker.add_item("L6 - FALLING HALF PIPE",CAUSEWAY_START+21)
	_tower_picker.add_item("LEVEL 7 - CAUSEWAY III", CAUSEWAY_START+6)
	for i in CausewayPlan.PERSONALITIES.size():
		_tower_picker.add_item("L7 - "+CausewayPlan.PERSONALITIES[i].to_upper(),THIRD_PERSONALITY_START+i)
	for i in CausewayPlan.NAMES.size():
		_tower_picker.add_item("L5 - "+CausewayPlan.NAMES[i].to_upper(),CAUSEWAY_START+1+i)
	for index in range(1, LevelRunGenerator.SEGMENT_COUNT + 1):
		_tower_picker.add_item("START AT TOWER %d" % index, index)
	_tower_picker.get_popup().max_size.y = 480
	_tower_picker.add_theme_font_size_override("font_size", 24)
	_menu_audio.watch(%BackButton)
	_menu_audio.watch(_start_button, &"equip")
	_menu_audio.watch(_tower_picker)
	mouse_filter = Control.MOUSE_FILTER_STOP
	%BackButton.pressed.connect(_on_back_pressed)
	_start_button.pressed.connect(_on_start_pressed)
	call_deferred("_ensure_rows_built")


func _ensure_rows_built() -> void:
	if _weapon_checks.is_empty():
		_build_weapon_rows()
	if _upgrade_rows_by_family.is_empty():
		_build_upgrade_rows()


func bind_state(state: RunUpgradeState) -> void:
	_state = state


func open() -> void:
	_ensure_rows_built()
	_elapsed = 0.0
	_reset_defaults()
	_update_status()
	visible = true
	_refresh_weapon_limits()
	_refresh_start_button()


func close() -> void:
	visible = false


func _reset_defaults() -> void:
	_tower_picker.select(0)
	for family in _weapon_checks.keys():
		var check: Button = _weapon_checks[family]
		check.button_pressed = false
		check.disabled = false
		_update_toggle_visual(false, check)
	for family in _upgrade_rows_by_family.keys():
		var row: Dictionary = _upgrade_rows_by_family[family]
		var check: Button = row.get("check")
		var spin: SpinBox = row.get("spin")
		if check != null:
			check.button_pressed = false
			_update_toggle_visual(false, check)
		if spin != null:
			spin.set_value_no_signal(0)


func _build_weapon_rows() -> void:
	if _weapon_rows == null:
		return
	for family in UpgradeCatalog.god_mode_weapon_families():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.custom_minimum_size.y = 84
		var check := _make_toggle_button()
		_menu_audio.watch(check)
		check.pressed.connect(_weapon_sound.bind(check))
		check.toggled.connect(_on_weapon_toggled.bind(family))
		check.toggled.connect(_update_toggle_visual.bind(check))
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(68, 68)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.texture = UpgradeCatalog.icon_for(UpgradeCatalog.unlock_id_for(family))
		var label := Label.new()
		label.text = UpgradeCatalog.display_name(UpgradeCatalog.unlock_id_for(family))
		label.theme_type_variation = &"HudLabel"
		label.add_theme_font_size_override("font_size", 23)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.draw.connect(_draw_row.bind(row, check))
		row.add_child(check)
		row.add_child(icon)
		row.add_child(label)
		_weapon_rows.add_child(row)
		_weapon_checks[family] = check


func _make_toggle_button() -> Button:
	var btn := Button.new()
	btn.toggle_mode = true
	btn.focus_mode = Control.FOCUS_ALL
	btn.custom_minimum_size = Vector2(32, 32)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.text = ""
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.08, 0.08, 0.1, 0.95)
	normal.border_color = Color(0.85, 0.72, 0.55, 0.85)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(4)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.border_color = Color(1.0, 0.95, 0.75, 1.0)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.22, 0.38, 0.45, 0.95)
	pressed.border_color = Color(0.55, 0.92, 0.98, 1.0)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", normal.duplicate())
	btn.add_theme_color_override("font_color", Color(0.55, 0.92, 0.98))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_font_size_override("font_size", 18)
	return btn


func _update_toggle_visual(pressed: bool, btn: Button) -> void:
	btn.text = "✓" if pressed else ""
	btn.get_parent().queue_redraw()


func _build_upgrade_rows() -> void:
	if _upgrade_rows == null:
		return
	for def in UpgradeCatalog.god_mode_stat_defs():
		var family: StringName = def.get("family")
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.custom_minimum_size.y = 50
		var check := _make_toggle_button()
		_menu_audio.watch(check, &"toggle")
		check.toggled.connect(_update_status)
		check.toggled.connect(_update_toggle_visual.bind(check))
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(36, 36)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.texture = def.get("icon") as Texture2D
		var label := Label.new()
		label.text = STAT_NAMES.get(family, def.label)
		label.theme_type_variation = &"HudLabel"
		label.add_theme_font_size_override("font_size", 23)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var spin := SpinBox.new()
		spin.min_value = 0
		spin.alignment = HORIZONTAL_ALIGNMENT_CENTER
		spin.add_theme_constant_override("buttons_width", 36)
		spin.add_theme_constant_override("buttons_vertical_separation", 2)
		for style in ["up_background", "down_background", "up_background_hovered", "down_background_hovered"]:
			var box := StyleBoxFlat.new()
			box.bg_color = Color("40637e") if style.ends_with("hovered") else Color("253e59")
			box.set_corner_radius_all(3)
			spin.add_theme_stylebox_override(style, box)
		spin.add_theme_font_size_override("font_size", 23)
		spin.get_line_edit().add_theme_font_size_override("font_size", 23)
		spin.gui_input.connect(_on_spin_input.bind(spin, check))
		spin.get_line_edit().gui_input.connect(_on_spin_key.bind(check))
		spin.custom_minimum_size.x = 126
		if def.get("kind") == UpgradeCatalog.GOD_MODE_KIND_PERCENT:
			spin.suffix = "%"
			var cap_percent := int(def.get("cap_percent", -1))
			spin.max_value = cap_percent if cap_percent >= 0 else UpgradeCatalog.GOD_MODE_PERCENT_MAX_UNCAPPED
		else:
			spin.max_value = 9999
		spin.value_changed.connect(_on_upgrade_value_changed.bind(family, def))
		var cap_label := Label.new()
		cap_label.add_theme_font_size_override("font_size", 19)
		cap_label.add_theme_color_override("font_color", Color("9ebbd2"))
		var cap_percent := int(def.get("cap_percent", -1))
		if cap_percent >= 0:
			cap_label.text = "Max %d%%" % cap_percent
		else:
			cap_label.text = ""
		cap_label.custom_minimum_size.x = 88
		cap_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.draw.connect(_draw_row.bind(row, check))
		row.add_child(check)
		row.add_child(icon)
		row.add_child(label)
		row.add_child(spin)
		row.add_child(cap_label)
		var column: VBoxContainer = %UtilityRows if family in SUPPORT else _upgrade_rows
		column.add_child(row)
		_upgrade_rows_by_family[family] = {
			"check": check,
			"spin": spin,
			"def": def,
		}


func _selected_weapon_count() -> int:
	var count := 0
	for family in _weapon_checks.keys():
		var check: Button = _weapon_checks[family]
		if check.button_pressed:
			count += 1
	return count


func _refresh_weapon_limits() -> void:
	var count := _selected_weapon_count()
	%WeaponsHeader.text = "WEAPONS    %d / %d" % [count, MAX_WEAPONS]
	var at_cap := count >= MAX_WEAPONS
	for family in _weapon_checks.keys():
		var check: Button = _weapon_checks[family]
		if not check.button_pressed:
			check.disabled = at_cap


func _refresh_start_button() -> void:
	_start_button.disabled = _selected_weapon_count() <= 0


func _weapon_sound(check: Button) -> void:
	_menu_audio.play(&"select" if check.button_pressed else &"toggle")


func _on_weapon_toggled(_pressed: bool, _family: StringName) -> void:
	_refresh_weapon_limits()
	_refresh_start_button()


func _update_status(_pressed: bool = false) -> void:
	%Status.text = "%d / %d upgrades enabled" % [_collect_enabled_stats().size(), _upgrade_rows_by_family.size()]


func _on_spin_input(event: InputEvent, spin: SpinBox, check: Button) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not spin.get_line_edit().get_rect().has_point(event.position):
			check.button_pressed = true


func _on_spin_key(event: InputEvent, check: Button) -> void:
	if event is InputEventKey and event.pressed and event.keycode in [KEY_UP, KEY_DOWN]:
		check.button_pressed = true


func _on_upgrade_value_changed(_value: float, family: StringName, def: Dictionary) -> void:
	var row: Dictionary = _upgrade_rows_by_family.get(family, {})
	var spin: SpinBox = row.get("spin")
	if spin == null:
		return
	row.check.button_pressed = true
	var clamped := int(spin.value)
	if def.get("kind") == UpgradeCatalog.GOD_MODE_KIND_PERCENT:
		clamped = UpgradeCatalog.clamp_god_mode_percent(family, clamped)
	else:
		clamped = UpgradeCatalog.clamp_god_mode_int(family, clamped)
	if int(spin.value) != clamped:
		spin.value = clamped


func _collect_weapons() -> PackedStringArray:
	var weapons := PackedStringArray()
	for family in UpgradeCatalog.god_mode_weapon_families():
		var check: Button = _weapon_checks[family]
		if check.button_pressed:
			weapons.append(String(family))
	return weapons


func _collect_enabled_stats() -> Dictionary:
	var stats := {}
	for family in _upgrade_rows_by_family.keys():
		var row: Dictionary = _upgrade_rows_by_family[family]
		var check: Button = row.get("check")
		var spin: SpinBox = row.get("spin")
		var def: Dictionary = row.get("def", {})
		if check == null or spin == null or not check.button_pressed:
			continue
		var value := int(spin.value)
		if def.get("kind") == UpgradeCatalog.GOD_MODE_KIND_PERCENT:
			value = UpgradeCatalog.clamp_god_mode_percent(family, value)
		else:
			value = UpgradeCatalog.clamp_god_mode_int(family, value)
		stats[family] = value
	return stats


func _on_back_pressed() -> void:
	if process_mode == Node.PROCESS_MODE_DISABLED:
		return
	_menu_audio.play(&"back")
	close()
	back_requested.emit()


func _on_start_pressed() -> void:
	if _selected_weapon_count() <= 0:
		return
	if wait_for_world:
		start_requested.emit()
		return
	if _state != null:
		_state.apply_god_mode_loadout(_collect_weapons(), _collect_enabled_stats())
	if _tower_picker.get_selected_id() > 0:
		var previous_mode := process_mode
		process_mode = Node.PROCESS_MODE_DISABLED
		_start_button.text = "LOADING..."
		await _start_at_tower(_tower_picker.get_selected_id())
		_start_button.text = "START RUN"
		process_mode = previous_mode
	close()
	started.emit()


func _start_at_tower(index: int) -> void:
	var rig := get_tree().get_first_node_in_group("player_rig") as PlayerRig
	var director := get_tree().get_first_node_in_group("eon_director") as EonDirector
	var terrain := get_tree().get_first_node_in_group("terrain_manager") as TerrainManager
	if rig == null:
		return
	if index >= CAUSEWAY_START:
		var course := get_tree().get_first_node_in_group("fallen_causeway")
		if course:
			var choice := index-CAUSEWAY_START
			if index>=THIRD_PERSONALITY_START and index<THIRD_PERSONALITY_START+CausewayPlan.PERSONALITIES.size():
				course.prepare_god_start(-1,3,index-THIRD_PERSONALITY_START)
			elif index>=SECOND_PERSONALITY_START and index<THIRD_PERSONALITY_START:
				course.prepare_god_start(-1,2,index-SECOND_PERSONALITY_START)
			elif index>=PERSONALITY_START and index<SECOND_PERSONALITY_START:
				course.prepare_god_start(-1,1,index-PERSONALITY_START)
			elif choice in [22,23]:
				course.prepare_arch_start(choice-20)
			elif choice==21:
				course.prepare_overhead_start()
			elif choice==20:
				course.prepare_rim_start()
			elif choice in [18,19]:
				course.prepare_arch_start(choice-18)
			elif choice>=10:
				course.prepare_channel_start(choice-10)
			elif choice in [7,8,9]:
				course.prepare_bowl_start(choice==8,choice==9)
			else:
				course.prepare_god_start(choice-1 if choice<=4 else -1,choice-3 if choice>4 else 1)
			await _finish_teleport(terrain,director)
		return
	for tower in get_tree().get_nodes_in_group("upgrade_tower"):
		if tower is UpgradeTower and tower.tower_index == index and not tower.is_bonus:
			var bosses := get_tree().get_first_node_in_group("boss_director") as BossDirector
			if bosses != null:
				bosses.prepare_god_mode_start(index)
			rig.teleport_in_front_of(tower.global_position)
			await _finish_teleport(terrain,director)
			return


func _finish_teleport(terrain: TerrainManager, director: EonDirector) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while terrain != null and terrain.spawn_progress() < 1.0 and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	if director != null and director.phase == EonDirector.Phase.AWAITING_EON:
		director._on_eon_collected()


func _process(delta: float) -> void:
	if visible:
		_elapsed += delta
		%FrameArt.animate(_elapsed)


func _draw_row(row: HBoxContainer, check: Button) -> void:
	var tint := Color("174056") if check.button_pressed else Color("101f35")
	row.draw_rect(Rect2(Vector2(-8,0), row.size + Vector2(16,0)), tint)
	if check.button_pressed:
		row.draw_rect(Rect2(-9, 0, 3, row.size.y), Color("75d9ff"))


func _style_action(button: Button, primary: bool) -> void:
	button.add_theme_font_override("font", BOLD)
	button.add_theme_font_size_override("font_size", 30)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var box := StyleBoxFlat.new()
		var active: bool = state in ["hover", "focus"]
		box.bg_color = Color("ffe5a7") if active else Color("ffcf78")
		if not primary or state == "disabled":
			box.bg_color = Color("203c56") if active else Color("15243b")
		box.border_color = Color("fedd94") if primary and state != "disabled" else Color("56728e")
		box.set_border_width_all(2)
		box.set_corner_radius_all(10)
		button.add_theme_stylebox_override(state, box)
	for key in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		button.add_theme_color_override(key, Color("161525") if primary else Color("b5e3ff"))
	button.add_theme_color_override("font_disabled_color", Color("899fb8"))
