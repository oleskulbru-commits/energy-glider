class_name UpgradeTowerMenu
extends CanvasLayer

signal closed
signal visit_opened(tower: UpgradeTower, arrival_reward: StringName)
signal selection_changed
signal offers_rerolled
signal visit_confirmed(upgrades: Array[StringName], is_bonus: bool, wait_until_dawn: bool)
signal visit_finished(tower_index: int, is_bonus: bool, picked: StringName)

const SELECTED_MODULATE := Color(1.0, 1.0, 1.0, 1.0)
const EMPTY_MODULATE := Color(0.72, 0.72, 0.72, 1.0)
const IDLE_FRAME := Color(1.0, 1.0, 1.0, 1.0)
const WEAPON_TRIM := Color("ff7159")
const WEAPON_INK := Color("260f19")
const EMPTY_FRAME := Color(0.55, 0.52, 0.48, 1.0)
const GLOW_INSET_L := 0.034
const GLOW_INSET_T := 0.063
const GLOW_INSET_R := 0.036
const GLOW_INSET_B := 0.059
const SELECT_GLOW := preload("res://assets/ui/upgrade_menu/card_select_glow.png")
const BORDER_BASE := preload("res://assets/ui/upgrade_menu/upgrade_card.png")
const BORDER_COMMON := preload("res://assets/ui/upgrade_menu/card_border_common.png")
const BORDER_UNCOMMON := preload("res://assets/ui/upgrade_menu/card_border_uncommon.png")
const BORDER_RARE := preload("res://assets/ui/upgrade_menu/card_border_rare.png")
const BORDER_EPIC := preload("res://assets/ui/upgrade_menu/card_border_epic.png")
const BORDER_LEGENDARY := preload("res://assets/ui/upgrade_menu/card_border_legendary.png")
const ICON_FRAME_COMMON := preload("res://assets/ui/upgrade_menu/icon_frame_common.png")
const ICON_FRAME_UNCOMMON := preload("res://assets/ui/upgrade_menu/icon_frame_uncommon.png")
const ICON_FRAME_RARE := preload("res://assets/ui/upgrade_menu/icon_frame_rare.png")
const ICON_FRAME_EPIC := preload("res://assets/ui/upgrade_menu/icon_frame_epic.png")
const ICON_FRAME_LEGENDARY := preload("res://assets/ui/upgrade_menu/icon_frame_legendary.png")
const IconHostScript := preload("res://scripts/ui/upgrade_icon_host.gd")
const PauseMenuScript = preload("res://scripts/ui/pause_menu.gd")
const ACTION_FONT := preload("res://assets/fonts/Rajdhani-Bold.ttf")
const UI := preload("res://scripts/ui/menu_style.gd")
const MOON := preload("res://assets/ui/upgrade_menu/wait_until_dawn_moon.png")
const TIERS := KeepGoingRewards.TIER_COLORS
@onready var _track: Control = %RewardTrack
var _reward_hover := false
const KEEP_FLASH_SECONDS := 0.5
var _preview_slot := -1
var _keep_flash := 0.0
const CLAIMED_TIP := "This reward has been claimed."
const CLAIMED_MARK := preload("res://assets/ui/upgrade_menu/reward_claimed.png")

@onready var _root: Control = %Root
@onready var _cards: HBoxContainer = %Cards
@onready var _wait_button: Button = %WaitButton
@onready var _keep_button: Button = %KeepButton

var _tower: UpgradeTower
var _state: RunUpgradeState
var _rig: PlayerRig
var _selected_slots: Array[int] = []
var _pick_limit := 1
@onready var _pick_hint := Label.new()
var _card_buttons: Array[Button] = []
var _card_frames: Array[Control] = []
var _button_style := StyleBoxEmpty.new()
var _glows: Array[TextureRect] = []
var _reward_slots: Array[Control] = []
var _reward_amounts: Array[Label] = []
var _reward_icons: Array[TextureRect] = []
var _reward_checks: Array[TextureRect] = []
var _duration_badges: Array[Control] = []
var _reward_tip: VBoxContainer
var _claimed_panel: PanelContainer
var _reward_tip_label: Label
var _wait_confirmation: Control
var _wait_confirm_title: Label
var _wait_confirm_body: Label
var _wait_ok: Button
var _wait_cancel: Button


@onready var _art = $Root/Center/FrameHost/FrameArt
@onready var _hint: Control = %TowerLabel.get_node("../HintLabel")
@onready var _actions: Control = %KeepButton.get_parent()
const FOLD_TIME := 0.48
var _action_time := 0.0
var _elapsed := 0.0
var _paid_slot := -1
@onready var _sparks := Control.new()
@onready var _reroll := Button.new()
var _reels := {}
var _spin_time := 0.0
var _completed_row: Array[Texture2D] = []
var _reward_reels: Dictionary = {}
var _reward_time := 0.0
var _rolling_rewards := false


func _ready() -> void:
	set_process(false)
	_sparks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sparks.z_index = 3
	_track.add_child(_sparks)
	_sparks.draw.connect(_draw_reward_fx)
	add_to_group("upgrade_tower_menu")
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_root.visible = false
	_wait_button.pressed.connect(_on_wait_pressed)
	_build_wait_confirmation()
	_keep_button.pressed.connect(_on_keep_pressed)
	_reroll.name = "SecondOpinion"
	_hint.add_child(_reroll)
	_reroll.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_reroll.offset_left = 28
	_reroll.offset_right = 330
	_reroll.offset_top = -31
	_reroll.offset_bottom = 31
	preload("res://scripts/ui/menu_style.gd").style(_reroll, true)
	_reroll.expand_icon = true
	_reroll.add_theme_constant_override("icon_max_width", 40)
	_reroll.pressed.connect(_on_reroll)
	_reroll.mouse_entered.connect(_show_reward_tip.bind(_reroll))
	_reroll.mouse_exited.connect(_hide_reward_tip)
	_cache_cards()
	_hint.add_child(_pick_hint)
	_pick_hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pick_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pick_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pick_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pick_hint.add_theme_font_override("font", ACTION_FONT)
	_pick_hint.add_theme_font_size_override("font_size", 46)
	_pick_hint.add_theme_color_override("font_color", Color("ffdf9f"))
	for i in _card_frames.size():
		var glow := TextureRect.new()
		glow.name = "SelectionGlow"
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glow.texture = SELECT_GLOW
		glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		glow.stretch_mode = TextureRect.STRETCH_SCALE
		glow.visible = false
		glow.z_index = 1
		_root.add_child(glow)
		_glows.append(glow)
	_root.resized.connect(_place_selection_glow)
	_build_reward_slots()


func is_open() -> bool:
	return visible


func open_for(tower: UpgradeTower, state: RunUpgradeState, rig: PlayerRig, restored_hp := 0) -> void:
	_tower = tower
	_state = state
	_rig = rig
	_selected_slots.clear()
	_pick_limit = 1
	_actions.hide()
	_action_time = 0.0
	%TowerLabel.text = "BONUS TOWER" if tower.is_bonus else "UPGRADE TOWER   /   %02d" % tower.tower_index
	_elapsed = 0.0
	_paid_slot = -1
	_completed_row.clear()
	_rolling_rewards = false
	var arrival_reward := _resolve_keep_going_arrival()
	_reroll.visible = state != null and state.rerolls_left > 0
	if _reroll.visible:
		_reroll.icon = state.keep_going_rewards.icon_for(KeepGoingRewards.SECOND_OPINION)
		_reroll.add_theme_color_override("icon_normal_color", Color("152234"))
		_reroll.add_theme_color_override("icon_hover_color", Color("152234"))
		_reroll.set_meta("reward_tip", "Second Opinion\nChange all upgrades and keep each rarity.\nWeapon unlocks and empty slots stay in place.\nUnused rerolls are kept.")
	_refresh_cards()
	_set_action_tips(restored_hp)
	_hide_wait_confirmation()
	visible = true
	_root.visible = true
	set_process(true)
	_process(0.0)
	get_tree().call_group("gameplay_music", "set_audible_while_paused", true)
	get_tree().paused = true
	var viewport := get_viewport()
	if viewport != null:
		viewport.gui_disable_input = false
	if _rig != null:
		_rig.release_look_mouse()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	visit_opened.emit(tower, arrival_reward)


func _cache_cards() -> void:
	_card_buttons.clear()
	_card_frames.clear()
	for child in _cards.get_children():
		var button := child.find_child("Button", true, false) as Button
		if button == null:
			continue
		var slot := _card_buttons.size()
		button.pressed.connect(_on_card_pressed.bind(slot))
		var inner := button.get_parent() as Control
		inner.draw.connect(_paint_card.bind(inner, slot))
		button.mouse_entered.connect(_highlight_card.bind(slot))
		button.mouse_exited.connect(_highlight_card.bind(slot))
		button.focus_entered.connect(_highlight_card.bind(slot))
		button.focus_exited.connect(_highlight_card.bind(slot))
		for style_name in ["normal", "hover", "pressed", "disabled", "focus"]:
			button.add_theme_stylebox_override(style_name, _button_style)
		button.icon = null
		button.expand_icon = false
		_ensure_icon_host(button)
		_card_buttons.append(button)
		_card_frames.append(child as Control)


func _paint_card(inner: Control, slot: int) -> void:
	if _card_buttons[slot].disabled:
		_paint_empty_card(inner)
		return
	var rarity := inner.get_node("RarityLabel") as Label
	var unlock := bool(_card_buttons[slot].get_meta("weapon_unlock", false))
	var tint := WEAPON_TRIM if unlock else rarity.get_theme_color("font_color")
	var accent := Color("ffc661") if slot in _selected_slots else tint
	var w := inner.size.x
	var h := inner.size.y
	var points := PackedVector2Array([
		Vector2(12,-8), Vector2(w-12,-8), Vector2(w+14,18), Vector2(w+14,h-6),
		Vector2(w-12,h+20), Vector2(12,h+20), Vector2(-14,h-6), Vector2(-14,18)
	])
	var top := Color(accent, 0.24)
	var bottom := Color(tint, 0.075)
	inner.draw_polygon(points, PackedColorArray([top,top,top,bottom,bottom,bottom,bottom,top]))
	if unlock:
		# A stamped nameplate and paired rails distinguish unlocks even in grayscale.
		var y := rarity.position.y + rarity.size.y * 0.5
		var plate := PackedVector2Array([Vector2(-3,y), Vector2(9,y-16), Vector2(w-9,y-16),
			Vector2(w+3,y), Vector2(w-9,y+16), Vector2(9,y+16)])
		inner.draw_colored_polygon(plate, accent)
		for side: int in [-1, 1]:
			var edge := 0.0 if side == -1 else w
			for inset: int in [6, 12]:
				var x := edge - side * inset
				inner.draw_polyline(PackedVector2Array([Vector2(x-side*5,y-7),
					Vector2(x,y), Vector2(x-side*5,y+7)]), WEAPON_INK, 2.5, true)
			var rail := edge + side * 10
			for offset in [40, h-81]:
				inner.draw_line(Vector2(rail,offset), Vector2(rail,offset+48), accent, 3, true)
	else:
		for x in [0.0, w-24.0]:
			inner.draw_line(Vector2(x,17), Vector2(x+24,17), accent, 2, true)


	if _card_buttons[slot].get_meta("legendary", false):
		for i in 9:
			var f := fmod(_elapsed * 0.34 + i * 0.37, 1.0)
			var pos := Vector2(-6 if i % 2 == 0 else w + 6, h * (1.0 - f))
			inner.draw_circle(pos, 2.5, Color("ffe79c", sin(f * PI)))


func _paint_empty_card(canvas: Control) -> void:
	var w := canvas.size.x
	var h := canvas.size.y
	var brass := Color("bf9965")
	var muted := Color("806548")
	var center := Vector2(w * 0.5, h * 0.45)
	var sky := Color("1c2330")
	var sand := Color("161925")
	var outline := PackedVector2Array([
		Vector2(12,-8), Vector2(w-12,-8), Vector2(w+14,18), Vector2(w+14,h-6),
		Vector2(w-12,h+20), Vector2(12,h+20), Vector2(-14,h-6), Vector2(-14,18)
	])
	canvas.draw_polygon(outline, PackedColorArray([sky,sky,sky,sand,sand,sand,sand,sky]))
	outline.append(outline[0])
	canvas.draw_polyline(outline, Color(muted, 0.65), 1.5, true)
	# A setting sun echoes the tower crest without a selectable rarity glow.
	for i in 2:
		canvas.draw_arc(center, 52 + 5 * i, PI, TAU, 48, muted, 1.5, true)
	for i in 13:
		var ray := Vector2.LEFT.rotated(PI * i / 12.0)
		canvas.draw_line(center + ray * 59, center + ray * (67 if i % 3 == 0 else 62), brass, 1.5, true)
	for i in 8:
		var y := 4.0 + i * 4.0
		var half_width := sqrt(34.0 * 34.0 - y * y)
		canvas.draw_line(center + Vector2(-half_width, -y), center + Vector2(half_width, -y),
			Color(brass, 0.38 + i * 0.08), 1.5 + i * 0.23, true)
	for i in 4:
		var span := [79, 47, 28, 13][i] as int
		canvas.draw_line(center + Vector2(-span, i * 6), center + Vector2(span, i * 6), brass, 1.6, true)
	canvas.draw_string(ACTION_FONT, Vector2(0, center.y + 63), "EMPTY",
		HORIZONTAL_ALIGNMENT_CENTER, int(w), 26, Color("dcc49c"))
	for y in [16.0, h - 5.0]:
		var p := Vector2(center.x, y)
		var direction := Vector2.DOWN if y < center.y else Vector2.UP
		canvas.draw_line(p, p + direction * 36, muted, 1.5, true)
		canvas.draw_colored_polygon(PackedVector2Array([p + Vector2.UP * 8, p + Vector2.RIGHT * 5,
			p + Vector2.DOWN * 8, p + Vector2.LEFT * 5]), brass)


func _highlight_card(slot: int) -> void:
	var button := _card_buttons[slot]
	if button.disabled:
		return
	var active := button.is_hovered() or button.has_focus() or slot in _selected_slots
	var brightness := 1.22 if active else 1.0
	_card_frames[slot].modulate = Color(brightness, brightness, brightness, _card_frames[slot].modulate.a)


func _refresh_cards() -> void:
	var offers := PackedStringArray()
	if _state != null and _tower != null:
		offers = _state.get_offers(_tower.tower_index)
	for i in _card_buttons.size():
		var button := _card_buttons[i]
		var wrapper := button.get_parent() as Control
		wrapper.queue_redraw()
		if wrapper == _cards:
			wrapper = button
		var frame := _card_frames[i] if i < _card_frames.size() else null
		if i >= offers.size():
			if frame != null:
				frame.visible = false
			wrapper.visible = false
			continue
		if frame != null:
			frame.visible = true
			frame.modulate = Color.WHITE
		wrapper.visible = true
		button.visible = true
		var id := StringName(offers[i])
		var empty := not _state.can_pick_offer(id)
		var unlock := not empty and UpgradeCatalog.is_weapon_unlock(id)
		button.set_meta("weapon_unlock", unlock)
		button.set_meta("legendary", not empty and UpgradeCatalog.rarity_of(id) == UpgradeCatalog.RARITY_LEGENDARY)
		if empty:
			_apply_empty_card(button, wrapper)
			continue
		button.disabled = false
		button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_highlight_card(i)
		button.icon = null
		button.text = ""
		button.set_meta("reward_tip", UpgradeCatalog.tower_tooltip(id))
		button.modulate = SELECTED_MODULATE
		_apply_icon(button, id)
		_apply_selection_frame(i, i in _selected_slots, false, _border_for(id))
		var rarity_label := wrapper.get_node_or_null("RarityLabel") as Label
		if rarity_label != null:
			if unlock:
				rarity_label.text = "NEW WEAPON"
				rarity_label.add_theme_font_override("font", ACTION_FONT)
				rarity_label.add_theme_font_size_override("font_size", 24)
				rarity_label.add_theme_color_override("font_color", WEAPON_INK)
			else:
				rarity_label.text = UpgradeCatalog.rarity_display_name(id)
				rarity_label.remove_theme_font_override("font")
				rarity_label.add_theme_font_size_override("font_size", 25)
				rarity_label.add_theme_color_override("font_color", UpgradeCatalog.rarity_color(id))
		var label := wrapper.get_node_or_null("NameLabel") as Label
		if label != null:
			label.text = UpgradeCatalog.display_name(id)
		_apply_bonus_label(wrapper, id)
	var remaining := 0
	if _state != null and _tower != null:
		remaining = _state.remaining_count(_tower.tower_index)
	var required := mini(_pick_limit, remaining)
	if not _actions.visible and (remaining == 0 or not _selected_slots.is_empty()):
		_actions.show()
		_animate_actions(0.0, GameSettings.preferences.get("reduced", false))
	var can_confirm := _selected_slots.size() == required and not _rolling_rewards
	_pick_hint.visible = _pick_limit > 1
	_hint.self_modulate.a = 0.0 if _pick_hint.visible else 1.0
	_pick_hint.text = "UPGRADES SELECTED    %d / %d" % [_selected_slots.size(), required]
	var bonus_stop := _tower != null and _tower.is_bonus
	if _wait_button != null:
		_wait_button.visible = not bonus_stop
		_wait_button.disabled = bonus_stop or not can_confirm
		_wait_button.modulate = EMPTY_MODULATE if _wait_button.disabled else Color.WHITE
	_keep_button.disabled = not can_confirm
	_keep_button.modulate = EMPTY_MODULATE if _keep_button.disabled else Color.WHITE
	if _reroll.visible:
		_update_reroll_button(offers)
	_refresh_reward_slots()
	call_deferred("_place_selection_glow")


func _apply_empty_card(button: Button, wrapper: Node) -> void:
	button.disabled = true
	button.mouse_default_cursor_shape = Control.CURSOR_ARROW
	button.icon = null
	button.text = ""
	button.set_meta("reward_tip", "")
	button.modulate = EMPTY_MODULATE
	_apply_icon(button, UpgradeCatalog.EMPTY_OFFER)
	var slot := _card_buttons.find(button)
	_apply_selection_frame(slot, false, true, BORDER_BASE)
	var rarity_label := wrapper.get_node_or_null("RarityLabel") as Label
	if rarity_label != null:
		rarity_label.text = ""
	var label := wrapper.get_node_or_null("NameLabel") as Label
	if label != null:
		label.text = ""
	_apply_bonus_label(wrapper, UpgradeCatalog.EMPTY_OFFER)


func _icon_frame_for(id: StringName) -> Texture2D:
	match UpgradeCatalog.rarity_of(id):
		UpgradeCatalog.RARITY_UNCOMMON:
			return ICON_FRAME_UNCOMMON
		UpgradeCatalog.RARITY_RARE:
			return ICON_FRAME_RARE
		UpgradeCatalog.RARITY_EPIC:
			return ICON_FRAME_EPIC
		UpgradeCatalog.RARITY_LEGENDARY:
			return ICON_FRAME_LEGENDARY
		_:
			return ICON_FRAME_COMMON


func _ensure_icon_host(button: Button) -> Control:
	var host := button.get_node_or_null("IconHost") as Control
	if host != null:
		return host
	host = Control.new()
	host.name = "IconHost"
	host.set_script(IconHostScript)
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.grow_horizontal = Control.GROW_DIRECTION_BOTH
	host.grow_vertical = Control.GROW_DIRECTION_BOTH
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.clip_contents = true
	host.add_child(icon)
	var frame := TextureRect.new()
	frame.name = "Frame"
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	host.add_child(frame)
	button.add_child(host)
	return host


func _apply_icon(button: Button, id: StringName) -> void:
	var host := _ensure_icon_host(button)
	var icon := host.get_node("Icon") as TextureRect
	var frame := host.get_node("Frame") as TextureRect
	if UpgradeCatalog.is_empty_offer(id):
		icon.texture = null
		frame.texture = null
		host.visible = false
		return
	icon.texture = UpgradeCatalog.icon_for(id)
	frame.texture = _icon_frame_for(id)
	frame.self_modulate = WEAPON_TRIM if UpgradeCatalog.is_weapon_unlock(id) else Color.WHITE
	host.visible = true


func _border_for(id: StringName) -> Texture2D:
	match UpgradeCatalog.rarity_of(id):
		UpgradeCatalog.RARITY_UNCOMMON:
			return BORDER_UNCOMMON
		UpgradeCatalog.RARITY_RARE:
			return BORDER_RARE
		UpgradeCatalog.RARITY_EPIC:
			return BORDER_EPIC
		UpgradeCatalog.RARITY_LEGENDARY:
			return BORDER_LEGENDARY
		_:
			return BORDER_COMMON


func _style_for(texture: Texture2D) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = texture
	box.content_margin_left = 24.0
	box.content_margin_top = 18.0
	box.content_margin_right = 24.0
	box.content_margin_bottom = 32.0
	box.draw_center = true
	return box


func _apply_selection_frame(slot: int, _selected: bool, empty: bool, border: Texture2D) -> void:
	if slot < 0 or slot >= _card_frames.size():
		return
	var frame := _card_frames[slot]
	if frame == null:
		return
	frame.add_theme_stylebox_override("panel", _style_for(border if border != null else BORDER_BASE))
	if empty:
		frame.self_modulate = EMPTY_FRAME
	elif _card_buttons[slot].get_meta("weapon_unlock", false):
		frame.self_modulate = WEAPON_TRIM
	else:
		frame.self_modulate = IDLE_FRAME


func _place_selection_glow() -> void:
	for i in _glows.size():
		if i in _selected_slots:
			_place_glow_for(_card_frames[i], _glows[i])
		else:
			_glows[i].hide()


func _place_glow_for(card: Control, glow: TextureRect) -> void:
	if card == null or not card.visible:
		glow.visible = false
		return
	var card_rect := card.get_global_rect()
	var to_local := _root.get_global_transform_with_canvas().affine_inverse()
	var origin := to_local * card_rect.position
	var card_size := to_local * card_rect.end - origin
	var inner_w := 1.0 - GLOW_INSET_L - GLOW_INSET_R
	var inner_h := 1.0 - GLOW_INSET_T - GLOW_INSET_B
	var glow_size := Vector2(card_size.x / inner_w, card_size.y / inner_h)
	glow.position = origin - Vector2(glow_size.x * GLOW_INSET_L, glow_size.y * GLOW_INSET_T)
	glow.size = glow_size
	glow.visible = true


func _apply_bonus_label(wrapper: Node, id: StringName) -> void:
	var bonus := wrapper.get_node_or_null("BonusLabel") as Label
	if bonus == null:
		return
	var lines := UpgradeCatalog.weapon_bonus_lines(id)
	if lines.is_empty():
		bonus.text = ""
		bonus.visible = false
		return
	bonus.visible = true
	bonus.text = "\n".join(lines)


func _update_reroll_button(offers: PackedStringArray) -> void:
	var available := false
	for id in offers:
		if UpgradeCatalog.can_reroll(StringName(id)):
			available = true
			break
	_reroll.disabled = not available or _state.rerolls_left == 0 or not _reels.is_empty()
	_reroll.text = "REROLL ALL   ×%d" % _state.rerolls_left
	if not _reels.is_empty():
		_reroll.text = "ROLLING..."
	elif not available:
		_reroll.text = "NO UPGRADES"
	elif _state.rerolls_left == 0:
		_reroll.text = "NO REROLLS LEFT"


func _on_reroll() -> void:
	if not visible or not _reroll.visible or _keep_flash > 0 or not _reels.is_empty() or _reroll.disabled:
		return
	var previous := _state.get_offers(_tower.tower_index).duplicate()
	if not _state.reroll_tower(_tower.tower_index):
		return
	offers_rerolled.emit()
	_hide_reward_tip()
	_selected_slots.clear()
	_place_selection_glow()
	_elapsed = maxf(_elapsed, 0.9)
	_refresh_cards()
	if GameSettings.preferences.get("reduced", false):
		return
	_spin_time = 0.0
	var offers := _state.get_offers(_tower.tower_index)
	for i in offers.size():
		if offers[i] == previous[i]:
			continue
		var button := _card_buttons[i]
		var icon := button.get_node("IconHost/Icon") as TextureRect
		var reel := Control.new()
		reel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.add_child(reel)
		reel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var rarity := UpgradeCatalog.rarity_of(StringName(offers[i]))
		var strip: Array[Texture2D] = [UpgradeCatalog.icon_for(StringName(previous[i]))]
		for family in [UpgradeCatalog.FAMILY_CRIT, UpgradeCatalog.FAMILY_DAMAGE,
				UpgradeCatalog.FAMILY_GLIDE, UpgradeCatalog.FAMILY_HEALTH, UpgradeCatalog.FAMILY_PROJECTILE]:
			strip.append(UpgradeCatalog.icon_for(UpgradeCatalog.make_id(family, rarity)))
		strip.append(icon.texture)
		reel.draw.connect(_draw_reel.bind(reel, strip, i))
		_reels[i] = reel
		button.set_meta("reward_tip", "")
		button.get_node("../NameLabel").modulate.a = 0.0
		button.get_node("../BonusLabel").modulate.a = 0.0
	_update_reroll_button(offers)


func _spin_duration(slot: int) -> float:
	return 0.72 + slot * 0.105


func _draw_reel(reel: Control, strip: Array[Texture2D], slot: int, reward := false) -> void:
	var clock := _reward_time if reward else _spin_time
	var t := clampf(clock / _spin_duration(slot), 0.0, 1.0)
	var progress := (1.0 - pow(1.0 - t, 2.4)) * (strip.size() - 1)
	var first := floori(progress)
	reel.draw_rect(Rect2(Vector2.ZERO, reel.size), Color("080d19"))
	for j in range(first, mini(first + 2, strip.size())):
		if strip[j] != null:
			var offset := Vector2.DOWN * (progress - j) * reel.size.y
			var tint: Color = TIERS[slot] if reward and strip[j] is AtlasTexture else Color.WHITE
			reel.draw_texture_rect(strip[j], Rect2(offset, reel.size), false, tint)
			if reward and j == 0 and not _completed_row.is_empty():
				reel.draw_texture_rect(CLAIMED_MARK, Rect2(offset, reel.size), false)


func _tick_reward_roll(delta: float, still: bool) -> void:
	_reward_time += delta
	if _reward_time < 0.0:
		return
	if not still and _reward_reels.is_empty():
		# Reuse the card reel animation without consuming RNG or changing offers.
		_refresh_reward_slots()
		var rewards: KeepGoingRewards = _state.keep_going_rewards
		var samples := [&"overdrive", &"ironclad", &"vampirism", &"fortune", &"berserker"]
		for i in _reward_slots.size():
			var target := _reward_icons[i].texture
			if target == null and _completed_row.is_empty():
				continue
			var strip: Array[Texture2D] = []
			strip.append(null if _completed_row.is_empty() else _completed_row[i])
			for j in samples.size():
				strip.append(rewards.icon_for(samples[(i + j) % samples.size()]))
			strip.append(target)
			var reel := Control.new()
			reel.mouse_filter = Control.MOUSE_FILTER_IGNORE
			reel.clip_contents = true
			_reward_slots[i].add_child(reel)
			reel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
			reel.draw.connect(_draw_reel.bind(reel, strip, i, true))
			_reward_reels[i] = reel
	for i in _reward_reels:
		_reward_reels[i].queue_redraw()
	if not still and _reward_time < _spin_duration(_reward_slots.size() - 1):
		return
	for reel in _reward_reels.values():
		reel.hide()
		reel.queue_free()
	_reward_reels.clear()
	_completed_row.clear()
	_rolling_rewards = false
	_paid_slot = -1
	_refresh_cards()


func _tick_reroll(delta: float) -> void:
	_spin_time += delta
	for i in _reels.keys():
		var reel: Control = _reels[i]
		if _spin_time < _spin_duration(i):
			reel.queue_redraw()
			continue
		reel.hide()
		reel.queue_free()
		_reels.erase(i)
		_card_buttons[i].get_node("../NameLabel").modulate.a = 1.0
		_card_buttons[i].get_node("../BonusLabel").modulate.a = 1.0
	if _reels.is_empty():
		_refresh_cards()


func _on_card_pressed(slot: int) -> void:
	if _keep_flash > 0 or not _reels.is_empty():
		return
	var offers := PackedStringArray()
	if _state != null and _tower != null:
		offers = _state.get_offers(_tower.tower_index)
	if slot < 0 or slot >= offers.size():
		return
	if not _state.can_pick_offer(StringName(offers[slot])):
		return
	_elapsed = maxf(_elapsed, 0.9)
	var changed := _pick_limit > 1 or slot not in _selected_slots
	if _pick_limit > 1 and slot in _selected_slots:
		_selected_slots.erase(slot)
	else:
		if _selected_slots.size() == _pick_limit:
			_selected_slots.pop_front()
		_selected_slots.append(slot)
	_refresh_cards()
	if changed:
		selection_changed.emit()


func _rescue_director() -> EonDirector:
	var director := get_tree().get_first_node_in_group("eon_director") as EonDirector
	return director if director != null and director.is_rescuing_eon() else null


func _wait_warning(director: EonDirector) -> String:
	var remaining := director.integrity_at_dawn()
	var damage := "E.O.N integrity will fall from %s to %s." % [director.integrity_text(), director.integrity_text(true)]
	if remaining <= 0.000001:
		return damage + "\nWaiting will destroy the E.O.N and end this run."
	return "Waiting costs %d integrity points.\n" % EonDirector.WAIT_DAMAGE + damage


func _build_wait_confirmation() -> void:
	_wait_confirmation = Control.new()
	_wait_confirmation.name = "WaitConfirmation"
	_wait_confirmation.visible = false
	_wait_confirmation.mouse_filter = Control.MOUSE_FILTER_STOP
	_wait_confirmation.z_index = 40
	_wait_confirmation.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_wait_confirmation)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.03, 0.72)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_wait_confirmation.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_wait_confirmation.add_child(center)
	var panel := UI.panel(center, Vector2(780, 0))
	var stack := UI.stack(panel, 22)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	_wait_confirm_title = UI.label(stack, "WAIT UNTIL DAWN?", 43, UI.GOLD)
	_wait_confirm_title.add_theme_font_override("font", UI.TITLE)
	_wait_confirm_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wait_confirm_body = UI.label(stack, "", 28, Color("ff7777"))
	_wait_confirm_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wait_confirm_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_wait_confirm_body.custom_minimum_size = Vector2(640, 72)
	var actions := UI.row(stack, 22)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	_wait_cancel = UI.button(actions, "GO BACK", _hide_wait_confirmation)
	_wait_ok = UI.button(actions, "WAIT UNTIL DAWN", _confirm_wait, true)
	for button in [_wait_cancel, _wait_ok]:
		button.custom_minimum_size = Vector2(280, 68)
	var menu_audio := get_node_or_null("/root/MenuAudio") as MenuAudioPlayer
	if menu_audio != null:
		menu_audio.watch(_wait_cancel)
		menu_audio.watch(_wait_ok)


func _show_wait_confirmation(director: EonDirector) -> void:
	var fatal := director.integrity_at_dawn() <= 0.000001
	_wait_confirm_title.text = "END THIS RUN?" if fatal else "WAIT UNTIL DAWN?"
	_wait_confirm_body.text = _wait_warning(director)
	_wait_ok.text = "END RUN" if fatal else "WAIT UNTIL DAWN"
	_wait_confirmation.show()
	_wait_cancel.grab_focus()


func _hide_wait_confirmation() -> void:
	if _wait_confirmation != null:
		_wait_confirmation.hide()


func _confirm_wait() -> void:
	_hide_wait_confirmation()
	_confirm_and_close(true)


func _unhandled_input(event: InputEvent) -> void:
	if _wait_confirmation == null or not _wait_confirmation.visible:
		return
	if event.is_action_pressed("ui_cancel"):
		_hide_wait_confirmation()
		get_viewport().set_input_as_handled()


func _on_wait_pressed() -> void:
	if _tower != null and _tower.is_bonus:
		return
	var director := _rescue_director()
	if director != null:
		if _wait_button.disabled or _wait_confirmation.visible:
			return
		_hide_reward_tip()
		_show_wait_confirmation(director)
		return
	_confirm_and_close(true)


func _on_keep_pressed() -> void:
	_confirm_and_close(false)


func _confirm_and_close(wait_until_dawn: bool) -> void:
	if _rolling_rewards or _keep_flash > 0 or not visible or not _reels.is_empty():
		return
	var took_unlock := false
	var picked: StringName = &""
	if _state != null and _tower != null:
		var required := mini(_pick_limit, _state.remaining_count(_tower.tower_index))
		if _selected_slots.size() != required:
			return
		var upgrades: Array[StringName] = []
		for slot in _selected_slots:
			var upgrade := _state.pick_offer(_tower.tower_index, slot)
			if upgrade != &"":
				upgrades.append(upgrade)
			if UpgradeCatalog.is_weapon_unlock(upgrade):
				took_unlock = true
			# One reaction per visit, favoring rare upgrades when several are picked.
			if picked == &"" or UpgradeCatalog.rarity_of(upgrade) in [
				UpgradeCatalog.RARITY_RARE, UpgradeCatalog.RARITY_EPIC, UpgradeCatalog.RARITY_LEGENDARY,
			]:
				picked = upgrade
		_state.note_visit_outcome(took_unlock)
		_commit_keep_going(wait_until_dawn)
		# Keep Going can defer the close until its reward animation has finished.
		var index := _tower.tower_index
		var bonus := _tower.is_bonus
		visit_confirmed.emit(upgrades, bonus, wait_until_dawn)
		closed.connect(func(): visit_finished.emit(index, bonus, picked), CONNECT_ONE_SHOT)
	if wait_until_dawn and _tower != null and not _tower.is_bonus:
		var director := _rescue_director()
		if director != null:
			director.wait_under_attack()
			if director.integrity == 0:
				_close()
				return
		_wait_until_dawn()
	if not wait_until_dawn and _preview_slot >= 0 and not GameSettings.preferences.get("reduced", false):
		_hide_reward_tip()
		_keep_flash = KEEP_FLASH_SECONDS
		return
	_close()


func _resolve_keep_going_arrival() -> StringName:
	if _state == null or _tower == null:
		return &""
	var rewards: KeepGoingRewards = _state.keep_going_rewards
	var tier := rewards.streak()
	# Arrival resets a completed streak. Save its artwork before paying gold.
	if not _tower.is_bonus and tier == KeepGoingRewards.TIER_GOLD:
		for i in tier:
			_completed_row.append(rewards.icon_for(rewards.paid_id(_tower.tower_index, i, false)))
	var paid := _state.pay_keep_going_arrival(_tower.tower_index, _tower.is_bonus)
	if paid != &"" and tier == KeepGoingRewards.TIER_GOLD:
		_completed_row.append(rewards.icon_for(paid))
		_rolling_rewards = _tower.tower_index < KeepGoingRewards.LAST_TOWER
		if _rolling_rewards and GameSettings.preferences.get("reduced", false):
			_completed_row.clear()
			_rolling_rewards = false
		elif _rolling_rewards:
			_reward_time = -FOLD_TIME - 0.78
	else:
		_completed_row.clear()
		if rewards.new_row_pending and rewards.shown_tier(_tower.tower_index, _tower.is_bonus) == 0:
			_rolling_rewards = not GameSettings.preferences.get("reduced", false)
			_reward_time = -0.22
			rewards.new_row_pending = false
	if not _tower.is_bonus and not _state.guarantee_summary.is_empty():
		%TowerLabel.text += "     /     " + _state.guarantee_summary
	if KeepGoingRewards.PERMANENT.has(paid):
		%TowerLabel.text += "     /     %s   +%d%%" % [
			String(paid).capitalize().to_upper(), KeepGoingRewards.PERMANENT[paid][tier]]
	if paid == KeepGoingRewards.EXTRA_CHOICES:
		_pick_limit = _state.keep_going_rewards.last_payout_amount
		%TowerLabel.text += "     /     EXTRA UPGRADE"
	if paid == KeepGoingRewards.SOLAR_EXTENSION:
		%TowerLabel.text += "     /     SOLAR EXTENSION   +%ds DAYLIGHT" % KeepGoingRewards.SOLAR_SECONDS[tier]
	if paid == KeepGoingRewards.SECOND_OPINION:
		%TowerLabel.text += "     /     SECOND OPINION"
	if _state.fortune_used > 0:
		%TowerLabel.text += "     /     FORTUNE   +%d LUCK" % _state.fortune_used
	if paid == KeepGoingRewards.FORTUNE and not _state.pending_fortune.is_empty():
		%TowerLabel.text += "     /     FORTUNE SAVED   +%d LUCK" % KeepGoingRewards.FORTUNE_LUCK[tier]
	if paid in KeepGoingRewards.CombatBonus.VALUES:
		%TowerLabel.text += "     /     " + _state.combat_bonus.hud_text(paid).to_upper()
	if paid in KeepGoingRewards.SHIELD_IDS:
		%TowerLabel.text += "     /     SHOCKWAVE SHIELD   ×%d" % _state.shield_charges
	if KeepGoingRewards.WILD_HP.has(paid):
		%TowerLabel.text += "     /     WILD REGENERATION   +%d HP / 3s" % _state.wild_regen_hp
	if _state.keep_going_rewards.is_extra_upgrade(paid):
		%TowerLabel.text += "     /     BONUS UPGRADE   •   %s   %s" % [
			UpgradeCatalog.rarity_display_name(paid), UpgradeCatalog.display_name(paid)]
	if paid != &"" and not GameSettings.preferences.get("reduced", false):
		_paid_slot = tier
	return paid


func _commit_keep_going(wait_until_dawn: bool) -> void:
	if _state == null or _tower == null or _state.keep_going_rewards == null:
		return
	if wait_until_dawn:
		_state.keep_going_rewards.wait_until_dawn()
	else:
		_state.keep_going_rewards.keep_going(_tower.tower_index, _tower.is_bonus)


func _build_reward_slots() -> void:
	for button in [_wait_button, _keep_button]:
		for state in ["normal","hover","focus","pressed","disabled","hover_pressed"]:
			button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		button.draw.connect(_draw_action.bind(button))
		button.mouse_entered.connect(_show_reward_tip.bind(button))
		button.mouse_exited.connect(_hide_reward_tip)
	_track.draw.connect(_draw_track)
	for i in KeepGoingRewards.TIER_COUNT:
		var slot := Control.new()
		slot.name = "RewardSlot%d" % i
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.visible = false
		slot.mouse_entered.connect(_on_reward_slot_mouse_entered.bind(slot))
		slot.mouse_exited.connect(_on_reward_slot_mouse_exited)
		slot.gui_input.connect(_on_reward_slot_input.bind(i))
		var icon := TextureRect.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.z_index = 1
		slot.add_child(icon)
		var mark := TextureRect.new()
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.texture = CLAIMED_MARK
		mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		mark.z_index = 2
		mark.visible = false
		icon.add_child(mark)
		mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var amount := Label.new()
		amount.mouse_filter = Control.MOUSE_FILTER_IGNORE
		amount.theme_type_variation = &"HudValue"
		amount.add_theme_font_size_override("font_size", 28)
		amount.add_theme_color_override("font_color", Color("fff1bd"))
		var badge := StyleBoxFlat.new()
		badge.bg_color = Color("160f08")
		badge.set_corner_radius_all(6)
		badge.set_content_margin(SIDE_LEFT, 6)
		badge.set_content_margin(SIDE_RIGHT, 6)
		amount.add_theme_stylebox_override("normal", badge)
		icon.add_child(amount)
		amount.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		amount.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		amount.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_reward_amounts.append(amount)
		var duration := Control.new()
		duration.name = "RunDuration"
		duration.mouse_filter = Control.MOUSE_FILTER_IGNORE
		duration.z_index = 4
		duration.size = Vector2(38, 28)
		duration.position = Vector2(3, 3)
		duration.draw.connect(_draw_duration_badge.bind(duration))
		slot.add_child(duration)
		_duration_badges.append(duration)
		_track.add_child(slot)
		_reward_slots.append(slot)
		_reward_icons.append(icon)
		_reward_checks.append(mark)
	if not _track.resized.is_connected(_layout_reward_slots):
		_track.resized.connect(_layout_reward_slots)
	_build_reward_tip()
	_layout_reward_slots()


func _layout_reward_slots() -> void:
	var cell := _track.size.x / _reward_slots.size()
	var side := minf(100, cell * 0.8)
	for i in _reward_slots.size():
		var slot := _reward_slots[i]
		slot.size = Vector2.ONE * side
		slot.position = Vector2(cell * (i + 0.5), _track.size.y * 0.5) - slot.size * 0.5
		_reward_icons[i].position = slot.size * 0.1
		_reward_icons[i].size = slot.size * 0.8
	_track.queue_redraw()


func _set_action_tips(restored_hp: int) -> void:
	var wait_tip := "Skip to dawn to avoid the dangers of the night."
	var keep_tip := "Keep travelling without resting through the night.\nYou don't want to stay out during the night. Nobody survives."
	var director := _rescue_director()
	if director != null:
		wait_tip = _wait_warning(director)
		keep_tip = "Keep racing toward the E.O.N.\nThe horde attacks faster after sunset."
	if _preview_slot >= 0:
		wait_tip += "\nYour reward streak resets to bronze."
		wait_tip += "\nThe next tower offers a new set of rewards."
		keep_tip += "\n\nReach the next tower to the west to claim"
		if _preview_slot == KeepGoingRewards.TIER_GOLD:
			keep_tip += "\nthe gold reward. The next tier is bronze."
		else:
			keep_tip += "\nthe highlighted reward and advance to the next tier."
	var healing := "\nYou recovered %d HP on arrival." % restored_hp
	if director != null:
		_wait_button.set_meta("reward_tip", wait_tip + healing)
		_keep_button.set_meta("reward_tip", keep_tip + healing)
		return
	_wait_button.set_meta("reward_tip", wait_tip + "\n\nEnemies despawn." + healing)
	_keep_button.set_meta("reward_tip", keep_tip + "\n\nEnemies remain active." + healing)


func _draw_duration_badge(badge: Control) -> void:
	var gold := Color("ffdc90")
	var box := preload("res://scripts/ui/menu_style.gd").box(Color("0a1020"), gold)
	badge.draw_style_box(box, Rect2(Vector2.ZERO, badge.size))
	var points := PackedVector2Array()
	for i in 49:
		var t := TAU * i / 48.0
		points.append(badge.size * 0.5 + Vector2(12 * sin(t), 6 * sin(2 * t)))
	badge.draw_polyline(points, gold, 3, true)


func _refresh_reward_slots() -> void:
	_layout_reward_slots()
	var rewards = null
	var open_tier := -1
	if _state != null and _tower != null and _state.keep_going_rewards != null:
		rewards = _state.keep_going_rewards
		open_tier = rewards.shown_tier(_tower.tower_index, _tower.is_bonus)
	_track.visible = open_tier >= 0 or not _completed_row.is_empty()
	_preview_slot = -1
	for i in _reward_slots.size():
		var slot := _reward_slots[i]
		var icon_tex: Texture2D = null
		var claimed := false
		var tip := ""
		var quantity := 0
		var id := StringName()
		if rewards != null and open_tier >= 0:
			if i < open_tier:
				id = rewards.paid_id(_tower.tower_index, i, _tower.is_bonus)
				icon_tex = rewards.icon_for(id)
				claimed = icon_tex != null
				if claimed:
					tip = rewards.claimed_tip(i)
			else:
				var steps := i - open_tier + 1
				id = rewards.preview_id(_tower.tower_index, _tower.is_bonus, steps)
				icon_tex = rewards.icon_for(id)
				if icon_tex != null:
					if i == open_tier:
						_preview_slot = i
					quantity = rewards.preview_amount(_tower.tower_index, _tower.is_bonus, steps)
					tip = rewards.offer_tip(id, quantity, steps, i)
		var format := "×%d" if id in [KeepGoingRewards.SATISFACTION, KeepGoingRewards.EXTRA_CHOICES] else "+%d"
		_reward_amounts[i].text = format % quantity if quantity > 0 else ""
		_reward_amounts[i].visible = quantity > 0
		_reward_amounts[i].set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
		var show := icon_tex != null
		_duration_badges[i].visible = show and rewards.lasts_entire_run(id)
		slot.visible = show
		slot.modulate.a = 0.68 if i > open_tier else 1.0
		slot.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if i == open_tier else Control.CURSOR_ARROW
		slot.set_meta("reward_tip", tip)
		slot.set_meta("claimed", claimed)
		slot.tooltip_text = ""
		slot.mouse_filter = Control.MOUSE_FILTER_STOP if show else Control.MOUSE_FILTER_IGNORE
		_reward_icons[i].texture = icon_tex
		_reward_icons[i].modulate = TIERS[i] if icon_tex is AtlasTexture else Color.WHITE
		_reward_checks[i].visible = claimed
		if _rolling_rewards or not _completed_row.is_empty():
			slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			slot.modulate = Color.WHITE
			_duration_badges[i].hide()
			_reward_amounts[i].hide()
			var completed := not _completed_row.is_empty() and _reward_time < 0.0
			slot.visible = icon_tex != null or not _completed_row.is_empty()
			_reward_icons[i].visible = completed
			_reward_checks[i].visible = completed
			if completed:
				_reward_icons[i].texture = _completed_row[i]
				_reward_icons[i].modulate = TIERS[i] if _completed_row[i] is AtlasTexture else Color.WHITE
		else:
			_reward_icons[i].show()


func _build_reward_tip() -> void:
	var style := UI.tooltip_box()
	_reward_tip = VBoxContainer.new()
	_reward_tip.add_theme_constant_override("separation", 10)
	_reward_tip.name = "RewardTip"
	_reward_tip.visible = false
	_reward_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reward_tip.z_index = 20
	var details := PanelContainer.new()
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.add_theme_stylebox_override("panel", style)
	_reward_tip.add_child(details)
	_reward_tip_label = Label.new()
	_reward_tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reward_tip_label.add_theme_font_size_override("font_size", 36)
	_reward_tip_label.add_theme_color_override("font_color", Color(0.97, 0.92, 0.78, 1.0))
	details.add_child(_reward_tip_label)
	_claimed_panel = PanelContainer.new()
	_claimed_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_claimed_panel.add_theme_stylebox_override("panel", style)
	var status := Label.new()
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.text = CLAIMED_TIP
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_font_size_override("font_size", 36)
	status.add_theme_color_override("font_color", Color("ffdf9f"))
	_claimed_panel.add_child(status)
	_reward_tip.add_child(_claimed_panel)
	_root.add_child(_reward_tip)


func _show_reward_tip(slot: Control, duration := false) -> void:
	if _reward_tip == null or _keep_flash > 0:
		return
	var text := "Lasts entire run" if duration else str(slot.get_meta("reward_tip", ""))
	if _reward_tip.visible and _reward_tip_label.text == text and _reward_tip.get_meta("anchor", null) == slot:
		return
	_reward_tip.set_meta("anchor", slot)
	if text.is_empty():
		_hide_reward_tip()
		return
	if slot is Button:
		_reward_tip_label.add_theme_font_override("font", ACTION_FONT)
		_reward_tip_label.add_theme_font_size_override("font_size", 26)
		_reward_tip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		_reward_tip_label.remove_theme_font_override("font")
		_reward_tip_label.add_theme_font_size_override("font_size", 36)
		_reward_tip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var warning := slot == _wait_button and _rescue_director() != null
	_reward_tip_label.add_theme_color_override("font_color", Color("ff6868") if warning else Color(0.97, 0.92, 0.78))
	_reward_tip_label.text = text
	_claimed_panel.visible = not duration and slot.get_meta("claimed", false)
	_reward_tip.visible = true
	var box := _reward_tip.get_combined_minimum_size()
	var origin := slot.global_position - _root.global_position
	var x := origin.x + slot.size.x * 0.5 - box.x * 0.5
	var top := origin.y if slot is Button else _track.global_position.y - _root.global_position.y - 12.0
	var y := top - box.y - 12.0
	x = clampf(x, 24.0, maxf(24.0, _root.size.x - box.x - 24.0))
	if y < 24.0:
		y = origin.y + slot.size.y + 18.0
	_reward_tip.position = Vector2(x, y)
	_reward_tip.size = box


func _hide_reward_tip() -> void:
	if _reward_tip != null:
		_reward_tip.visible = false


func _on_reward_slot_mouse_entered(slot: Control) -> void:
	if _keep_flash > 0:
		return
	_reward_hover = _preview_slot >= 0 and slot == _reward_slots[_preview_slot]
	_show_reward_tip(slot)


func _on_reward_slot_mouse_exited() -> void:
	_reward_hover = false
	_hide_reward_tip()


func _on_reward_slot_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseMotion:
		var badge := _duration_badges[index]
		_show_reward_tip(_reward_slots[index], badge.visible and badge.get_rect().has_point(event.position))
		return
	if index != _preview_slot or _keep_button == null or _keep_button.disabled:
		return
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			_on_keep_pressed()


func _wait_until_dawn() -> void:
	var expedition := get_tree().get_first_node_in_group("expedition_state") as ExpeditionState
	if expedition != null:
		expedition.end_day()
	else:
		var day_night := get_tree().get_first_node_in_group("day_night_cycle") as DayNightCycle
		if day_night != null:
			day_night.skip_to_dawn()
	if _rig != null and _tower != null:
		# A retry also skips the clock to dawn. Only an explicit rest cleans the gear.
		var glider := _rig.get_glider()
		if glider != null:
			glider.clear_accumulated_sand()
	_clear_enemies_until_dawn_grace()


func _close() -> void:
	_hide_wait_confirmation()
	_keep_flash = 0.0
	_reward_hover = false
	set_process(false)
	_hide_reward_tip()
	visible = false
	_root.visible = false
	_selected_slots.clear()
	_place_selection_glow()
	# Both choices resume here, including Keep Going after its reward animation.
	if _rig != null and _tower != null:
		_rig.teleport_in_front_of(_tower.global_position)
	get_tree().paused = false
	get_tree().call_group("gameplay_music", "set_audible_while_paused", false)
	if _rig != null and PauseMenuScript.should_capture_look_after_unpause(get_tree()):
		_rig.capture_look_mouse()
	_tower = null
	closed.emit()


func _clear_enemies_until_dawn_grace() -> void:
	var spawner := get_tree().get_first_node_in_group("enemy_stream_spawner") as EnemyStreamSpawner
	if spawner != null:
		spawner.reset_after_dawn()


func _animate_actions(delta: float, still: bool) -> void:
	if not _actions.visible or _action_time >= FOLD_TIME + 0.7:
		return
	_action_time = FOLD_TIME + 0.7 if still else _action_time + delta
	var t := minf(_action_time / FOLD_TIME, 1.0)
	# Rotate down from the top edge, then settle after a small overshoot.
	var angle := smoothstep(0.0, 0.82, t) * PI * 0.5
	var drop := sin(angle) + 0.045 * sin(PI * smoothstep(0.56, 1.0, t))
	_actions.pivot_offset = Vector2(_actions.size.x * 0.5, 0)
	_actions.scale = Vector2(0.96 + 0.04 * drop, maxf(0.01, drop))
	var light := lerpf(0.48, 1.0, smoothstep(0.0, 0.84, t))
	_actions.modulate = Color(light, light, light, smoothstep(0.0, 0.26, t))
	if _paid_slot >= 0:
		_reward_checks[_paid_slot].modulate.a = smoothstep(FOLD_TIME, FOLD_TIME + 0.2, _action_time)


func _process(delta: float) -> void:
	if not _reels.is_empty():
		_tick_reroll(delta)
	if _keep_flash > 0:
		_keep_flash -= delta
		if _keep_flash <= 0:
			_close()
			return
	var still: bool = GameSettings.preferences.get("reduced",false)
	_elapsed = 2.0 if still else _elapsed + delta
	_art.animate(_elapsed)
	_root.modulate.a = smoothstep(0.0, 0.18, _elapsed)
	_art.modulate.a = smoothstep(0.08, 0.3, _elapsed)
	%TowerLabel.modulate.a = smoothstep(0.2, 0.4, _elapsed)
	_hint.modulate.a = smoothstep(0.26, 0.46, _elapsed)
	_animate_actions(delta, still)
	if _rolling_rewards and _actions.visible:
		_tick_reward_roll(delta, still)
	var hovered := get_viewport().gui_get_hovered_control()
	for i in _card_frames.size():
		var card := _card_frames[i]
		var button := _card_buttons[i]
		if hovered != null and not button.disabled and (hovered == card or card.is_ancestor_of(hovered)):
			_show_reward_tip(button)
		elif _reward_tip.visible and _reward_tip.get_meta("anchor", null) == button:
			_hide_reward_tip()
		if not card.visible:
			continue
		var intro := smoothstep(0.0, 0.22, _elapsed - 0.32 - i * 0.06)
		card.modulate.a = intro
		var lift := -8.0 if not still and button.is_hovered() and not button.disabled else 0.0
		if intro < 1.0:
			card.position.y = 22.0 * (1.0 - intro)
		else:
			card.position.y = lerpf(card.position.y, lift, 1.0 - exp(-delta * 22.0))
		if button.get_meta("legendary", false):
			(button.get_parent() as Control).queue_redraw()
	if not _selected_slots.is_empty():
		_place_selection_glow()
		for slot in _selected_slots:
			_glows[slot].modulate.a = 0.86 + 0.14 * sin(_elapsed * 4.0)
	for i in _reward_icons.size():
		var brightness := 1.0
		if i == _preview_slot and not _rolling_rewards:
			brightness += 0.5 * pow(maxf(0, sin(_elapsed * 2.8)), 10)
		_reward_icons[i].self_modulate = Color(brightness, brightness, brightness)
		if i != _paid_slot:
			_reward_checks[i].modulate.a = 1.0
	_keep_button.queue_redraw()
	_sparks.queue_redraw()


func _draw_reward_fx() -> void:
	if not _rolling_rewards and _preview_slot >= 0 and not GameSettings.preferences.get("reduced", false):
		_draw_preview_lights(_reward_slots[_preview_slot], TIERS[_preview_slot])
	var gold := Color("ffe7a5")
	var progress := (_action_time - FOLD_TIME) / 0.62
	if _paid_slot < 0 or progress < 0 or progress >= 1:
		return
	var slot := _reward_slots[_paid_slot]
	var origin := slot.position + slot.size * 0.5
	for i in 24:
		var axis := Vector2.RIGHT.rotated(i * TAU / 24)
		var radius := (72 + i % 5 * 10) * (1 - pow(1 - progress, 3))
		var point := origin + axis * radius + Vector2.DOWN * 28 * progress * progress
		_sparks.draw_line(point, point + axis * 9, Color(gold, 1 - progress), 3, true)


func _draw_preview_lights(slot: Control, tint: Color) -> void:
	var core := tint.lightened(0.65)
	var strength := 0.48
	if _keep_flash > 0:
		strength = 0.75 + 0.25 * sin(PI * _keep_flash / KEEP_FLASH_SECONDS)
	var center := slot.position + slot.size * 0.5
	# Follow the center of the 2 px stroke, including its rounded corners.
	var half_side := slot.size.x * 0.5 - 1.0
	var inner := half_side - 9.0
	var speeds := [0.36, 0.57, 0.83, 0.45, 0.68]
	for i in speeds.size():
		var phase: float = _elapsed * speeds[i] + i * 0.2
		for j in 7:
			var ray := Vector2.RIGHT.rotated(TAU * (phase - j * 0.007))
			var edge := ray * (half_side / maxf(absf(ray.x), absf(ray.y)))
			var base := edge.clampf(-inner, inner)
			var point := center + base + (edge - base).normalized() * 9.0
			var alpha := strength * (1.0 - j / 7.0)
			_sparks.draw_circle(point, 7.0, Color(tint, alpha * 0.08), true, -1, true)
			_sparks.draw_circle(point, 2.7, Color(tint, alpha * 0.7), true, -1, true)
			if j == 0:
				_sparks.draw_circle(point, 1.8, Color(core, alpha), true, -1, true)


func _draw_action(button: Button) -> void:
	var keep := button == _keep_button
	var accent := Color("ffca72") if keep else Color("88dcff")
	var active := not button.disabled and (button.is_hovered() or button.has_focus() or (keep and _reward_hover))
	var w := button.size.x
	var h := button.size.y
	var y := h * 0.5
	var edge := PackedVector2Array([Vector2(3,y),Vector2(44,4),Vector2(w-44,4),
		Vector2(w-3,y),Vector2(w-44,h-4),Vector2(44,h-4)])
	var base := Color("382313") if keep else Color("0b263f")
	var bright := base.lerp(accent,0.42 if active else 0.20)
	button.draw_polygon(edge,PackedColorArray([bright,bright,base,base,base,base]))
	edge.append(edge[0])
	button.draw_polyline(edge,Color(accent,0.18),9,true)
	button.draw_polyline(edge,accent,3 if active else 2,true)
	for sign_y in [-1,1]:
		var line_y: float = y + sign_y * (y-11)
		button.draw_line(Vector2(55,line_y),Vector2(w-55,line_y),Color(accent,0.42),1.5,true)
	var origin := Vector2(84,y)
	if keep:
		var animate: bool = not button.disabled and not GameSettings.preferences.get("reduced",false)
		for i in 3:
			var wave := sin(_elapsed * 5.0 - i * 1.35) if animate else 0.0
			var point := origin + Vector2(15*i-8,0)
			var arrow := PackedVector2Array([point-Vector2(14,17),point,point+Vector2(-14,17)])
			button.draw_polyline(arrow,Color(accent,0.72+0.28*wave),5,true)
	else:
		button.draw_texture_rect(MOON,Rect2(origin-Vector2(25,25),Vector2(50,50)),false)
	var caption := "KEEP GOING" if keep else "WAIT UNTIL DAWN"
	button.draw_string(ACTION_FONT,Vector2(117,y+13),caption,HORIZONTAL_ALIGNMENT_CENTER,int(w-166),36,Color.WHITE if active else accent)


func _draw_track() -> void:
	var w := _track.size.x
	_track.draw_string(ACTION_FONT,Vector2(0,13),"REWARDS",HORIZONTAL_ALIGNMENT_CENTER,int(w),24,Color("ffdc9a"))
	# Connect the button tip to each slot centre, behind the opaque frames.
	var start := _keep_button.position - _track.position + Vector2(_keep_button.size.x - 3, _keep_button.size.y * 0.5)
	for i in _reward_slots.size():
		var target := _reward_slots[i].get_rect().get_center()
		var metal: Color = TIERS[i]
		_track.draw_line(start, target, Color(metal, 0.16), 11, true)
		_track.draw_line(start, target, metal, 4, true)
		_track.draw_line(start, target, metal.lightened(0.45), 1, true)
		start = target
	for i in _reward_slots.size():
		var slot := _reward_slots[i]
		var tint: Color = TIERS[mini(i, TIERS.size()-1)]
		var frame := Rect2(slot.position,slot.size)
		var box := preload("res://scripts/ui/menu_style.gd").box(Color("101624"),tint)
		_track.draw_style_box(box,frame)
		if not slot.visible:
			var c := frame.get_center()
			_track.draw_polyline(PackedVector2Array([c+Vector2.UP*11,c+Vector2.RIGHT*9,
				c+Vector2.DOWN*11,c+Vector2.LEFT*9,c+Vector2.UP*11]),Color(tint,0.65),2,true)
