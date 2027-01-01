class_name GliderHUD
extends CanvasLayer

signal bonus_radar_changed(phase: int, failed: bool)
signal aim_engaged
signal aim_locked
signal aim_released

const BONUS_RADAR_DELAY_SEC := 2.0
const BONUS_RADAR_PING_SEC := 1.0
const BONUS_RADAR_SCAN_SEC := 3.0
const BONUS_RADAR_HOLD_SEC := 5.0
const RADAR_IDLE := 0
const RADAR_PING := 1
const RADAR_SCAN := 2
const RADAR_TYPE := 3 # Result cue used by TowerAudio.
const EonDirectorScript = preload("res://scripts/game/eon_director.gd")
const LaserTargetReticleUIScript = preload("res://scripts/ui/laser_target_reticle_ui.gd")
const DeathStatsPanelScript = preload("res://scripts/ui/death_stats_panel.gd")
const RunDamageStatsScript = preload("res://scripts/game/run_damage_stats.gd")
const AimBracket := preload("res://scripts/ui/aim_bracket.gd")
const Pad := preload("res://scripts/input/controller_input.gd")

const DAMAGE_FLASH_COLOR := Color(0.92, 0.1, 0.06, 1.0)
const DAMAGE_FLASH_HEAVY_THRESHOLD := 10
const DAMAGE_FLASH_PEAK_HEAVY := 0.55
const DAMAGE_FLASH_PEAK_LIGHT := 0.24
const DAMAGE_FLASH_FADE_HEAVY_SEC := 0.45
const DAMAGE_FLASH_FADE_LIGHT_SEC := 0.25
const AIM_LOCK_REARM_SEC := 0.35

@onready var _menu_audio := $"/root/MenuAudio" as MenuAudioPlayer
const BonusTowerReadout := preload("res://scripts/ui/bonus_tower_readout.gd")
const FlightProjection := preload("res://scripts/ui/flight_projection.gd")
const Readouts := preload("res://scripts/ui/flight_readouts.gd")
const PROMPT_FONT_SIZE := 14
const SHORTCUT_CAPTION := "CONTROLS"
const AIM_CAPTION := "HOLD TO AIM"
const PROMPT_HEIGHT := 26.0
const KEY_SEPARATOR_WIDTH := 15.0

@onready var _radar: BonusTowerReadout = $FlightReadouts/BonusTower
@onready var _projection: FlightProjection = $FlightProjection
@onready var _readouts: Readouts = $FlightReadouts
@onready var _controls_shortcut := Button.new()
var _controls_keys := PackedStringArray()
var _aim_keys := PackedStringArray()
var _key_widths := PackedFloat32Array()
@onready var _stopped_overlay: PanelContainer = %StoppedOverlay
@onready var _fail_fade: ColorRect = %FailFade
@onready var _laser_hit_hue: ColorRect = %LaserHitHue
@onready var _death_stats_panel: DeathStatsPanelScript = %DeathStatsPanel
@onready var _stopped_distance: Label = %StoppedDistance
@onready var _death_buttons: HBoxContainer = %DeathButtons
@onready var _try_again_button: Button = %TryAgainButton
@onready var _restart_button: Button = %RestartButton
@onready var _main_menu_button: Button = %MainMenuButton
@onready var _eon_tracker: PanelContainer = %EonTracker
@onready var _eon_tracker_label: Label = %EonTrackerLabel
@onready var _sail_chip: PanelContainer = %SailChip
@onready var _sail_label: Label = %SailLabel
@onready var _day_label: Label = %DayLabel
@onready var _compass_bar: CompassBar = %CompassBar
@onready var _boss_health_panel: PanelContainer = %BossHealthPanel
@onready var _boss_health_label: Label = %BossHealthLabel
@onready var _boss_health_bar: ProgressBar = %BossHealthBar
@onready var _stopped_summary: Label = %StoppedSummary
@onready var _night_warning_panel: PanelContainer = %NightWarningPanel
@onready var _night_warning_label: Label = %NightWarningLabel
@onready var _safe_chip: PanelContainer = %SafeChip
@onready var _safe_label: Label = %SafeLabel
@onready var _outpost_board: PanelContainer = %OutpostBoard
@onready var _outpost_board_label: Label = %OutpostBoardLabel
@onready var _upgrade_panel: PanelContainer = %UpgradePanel
@onready var _permanent_rows: GridContainer = %PermanentRows
@onready var _temporary_rows: VBoxContainer = %TemporaryRows
const HUD_STYLE := preload("res://scripts/ui/flight_hud_style.gd")
@onready var _aim_chip: Control = %AimChip
@onready var _aim_reticle_layer: Control = %AimReticleLayer
@onready var _laser_target_reticle: LaserTargetReticleUIScript = %LaserTargetReticle

var _rig: PlayerRig
var _player: GliderPlayer
var _camera: GliderCamera
var _run_score: RunScore
var _expedition: ExpeditionState
var _director: EonDirectorScript
var _night_survival: NightSurvival
var _day_night: DayNightCycle
var _health: PlayerHealth
var _aim_hint_left := 5.0
var _aim_active := false
var _manual_aim_sec := 0.0
var _lock_linger := 0.0
var _aim_reticle_pool: Array[AimBracket] = []
var _day_summary_timer := 0.0
var _night_warning_timer := 0.0
var _bonus_radar_delay := 0.0
var _bonus_radar_pending_level := 0
var _bonus_radar_pinged: Dictionary = {}
var _bonus_radar_phase := 0
var _bonus_radar_phase_t := 0.0
var _bonus_radar_failed := false
var _bonus_radar_entry: Dictionary = {}
var _bonus_objective_index := -1
var _level_progress: Node
var _boss_director: Node
var _safe_pulse_time := 0.0
var _fail_fade_tween: Tween
var _fail_fade_active := false
var _death_board_populated := false
var _laser_hit_hue_tween: Tween
var _critical_pulse := 0.0
var _fail_overlay_style: StyleBoxEmpty
var _location_timer := 0.0


const MenuUI := preload("res://scripts/ui/menu_style.gd")
# Inherited combat scenes swap the HUD script before it enters the tree.
@onready var _sunset := ColorRect.new()


func _layout_flight_hud() -> void:
	var screen := get_viewport().get_visible_rect().size
	var unit := minf(screen.x / 1280.0, screen.y / 720.0)
	var factor := float(GameSettings.preferences.get("hud_size", 100)) / 100.0
	var span := 440.0 * unit
	_compass_bar.custom_minimum_size = Vector2(span, 48 * unit * factor)
	_boss_health_panel.custom_minimum_size.x = span
	_boss_health_bar.custom_minimum_size.x = span - 48.0
	$TopCenter.offset_left = -span * 0.5
	$TopCenter.offset_right = span * 0.5
	$TopCenter.offset_top = Readouts.COMPASS_TOP * unit - 8
	_radar.set_layout(unit, factor)
	_position_flight_prompts()
	# Keep the landing cue just above the battery caption.
	_sail_chip.offset_right = -38.0 * unit
	_sail_chip.offset_left = _sail_chip.offset_right - 96.0 * factor
	_sail_chip.offset_bottom = -(66.0 + 42.0 * factor) * unit
	_sail_chip.offset_top = _sail_chip.offset_bottom - maxf(48.0, 52.0 * factor)
	# Leave room for the Vestige counter, including at the largest HUD size.
	_outpost_board.position = Vector2(screen.x - 38.0 * unit - _outpost_board.size.x,
		(60.0 + 25.0 * factor) * unit)
	_outpost_board.offset_bottom = _outpost_board.offset_top
	_layout_upgrade_panel()


func _layout_upgrade_panel() -> void:
	# The outpost text can grow past its authored bottom offset.
	var board := _outpost_board.get_rect()
	var top := board.end.y + 10.0 if _outpost_board.visible else board.position.y
	var content := _upgrade_panel.get_combined_minimum_size()
	# A full build beside an outpost must still clear the landing cue and battery.
	var room := maxf(1.0, _sail_chip.position.y - top - 10.0)
	var fit := minf(1.0, room / maxf(content.y, 1.0))
	_upgrade_panel.size = content
	_upgrade_panel.scale = Vector2.ONE * fit
	_upgrade_panel.position = Vector2(board.end.x - content.x * fit, top)
	_layout_biome_title()


func _layout_biome_title() -> void:
	# A full two-column build and the bonus scan can both reach into the
	# title at large HUD sizes. Keep the announcement centred between them.
	var inset := 0.0
	if _radar.visible:
		inset = _radar.position.x + 332.0 * _radar.scale.x
	if _upgrade_panel.visible:
		inset = maxf(inset, get_viewport().get_visible_rect().size.x - _upgrade_panel.position.x)
	_readouts.biome_title.side_inset = inset


func apply_preferences() -> void:
	_layout_flight_hud()
	var factor := float(GameSettings.preferences.get("hud_size",100)) / 100.0
	var reduced := bool(GameSettings.preferences.get("reduced", false))
	_projection.preferences(factor, reduced)
	_readouts.preferences(factor, reduced)
	for label in find_children("*","Label",true,false):
		if _stopped_overlay.is_ancestor_of(label):
			continue
		if not label.has_meta("hud_base_size"):
			label.set_meta("hud_base_size",label.get_theme_font_size("font_size"))
		label.add_theme_font_size_override("font_size",roundi(float(label.get_meta("hud_base_size")) * factor))


func _ready() -> void:
	add_to_group("preferences_listener")
	HUD_STYLE.apply(self)
	_controls_shortcut.name = "ControlsShortcut"
	_controls_shortcut.focus_mode = Control.FOCUS_NONE
	_controls_shortcut.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_controls_shortcut.flat = true
	for state in ["hover", "pressed", "hover_pressed"]:
		_controls_shortcut.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_controls_shortcut.hide()
	_readouts.add_child(_controls_shortcut)
	_controls_shortcut.draw.connect(_draw_flight_prompt.bind(_controls_shortcut))
	_aim_chip.draw.connect(_draw_flight_prompt.bind(_aim_chip))
	_readouts.weapon_layout_changed.connect(_position_flight_prompts)
	_connect_controls_shortcut.call_deferred()
	get_viewport().size_changed.connect(_layout_flight_hud)
	get_viewport().size_changed.connect(_layout_night_warning)
	$TopCenter.resized.connect(_layout_night_warning)
	_night_warning_panel.minimum_size_changed.connect(_layout_night_warning)
	_upgrade_panel.minimum_size_changed.connect(_layout_upgrade_panel)
	_upgrade_panel.visibility_changed.connect(_layout_upgrade_panel)
	_radar.visibility_changed.connect(_layout_biome_title)
	_outpost_board.resized.connect(_layout_upgrade_panel)
	_outpost_board.visibility_changed.connect(_layout_upgrade_panel)
	apply_preferences()
	_sunset.material = preload("res://themes/dune_sky.tres")
	_sunset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sunset.hide()
	_stopped_overlay.add_child(_sunset)
	_stopped_overlay.move_child(_sunset,0)
	var shade := ColorRect.new()
	shade.color = Color("26050bc4")
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sunset.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.draw.connect(_draw_embers.bind(shade))
	for b in [_try_again_button,_restart_button,_main_menu_button]:
		_menu_audio.watch(b)
		MenuUI.style(b, b == _try_again_button)
		b.custom_minimum_size = Vector2(342,72)
	_death_buttons.add_theme_constant_override("separation",22)
	$StoppedOverlay/Margin.add_theme_constant_override("margin_bottom",64)
	layer = 10
	add_to_group("glider_hud")
	add_to_group(&"input_prompts")
	preload("res://scripts/ui/controller_hints.gd").new().mount(
		self, _death_buttons, _try_again_button, false, $StoppedOverlay/Margin/VBox/Scroll)
	update_input_prompts()
	_rig = get_parent() as PlayerRig
	if _rig != null:
		_player = _rig.get_node_or_null("Glider") as GliderPlayer
		_camera = _rig.get_node_or_null("Glider/GliderCamera") as GliderCamera
		if _camera == null:
			_camera = _rig.get_node_or_null("Glider/Camera3D") as GliderCamera
	else:
		_player = get_parent() as GliderPlayer
	_run_score = get_tree().get_first_node_in_group("run_score") as RunScore
	_expedition = get_tree().get_first_node_in_group("expedition_state") as ExpeditionState
	_director = get_tree().get_first_node_in_group("eon_director") as EonDirectorScript
	_night_survival = get_tree().get_first_node_in_group("night_survival") as NightSurvival
	if _director != null:
		_director.integrity_changed.connect(_on_integrity_changed)
		_director.objective_changed.connect(_on_objective_changed)
		_director.run_started.connect(_on_run_started)
		if not _director.attempt_started.is_connected(_on_attempt_started):
			_director.attempt_started.connect(_on_attempt_started)
		_on_integrity_changed(_director.integrity)
		_on_objective_changed(_director.get_objective_text())
	if _night_survival != null:
		_night_survival.night_warning.connect(_on_night_warning)
		_night_survival.safe_changed.connect(_on_night_safe_changed)
		_on_night_safe_changed(_night_survival.is_safe())
	_day_night = get_tree().get_first_node_in_group("day_night_cycle") as DayNightCycle
	if _day_night != null:
		_day_night.dawn.connect(_clear_night_warning)
	if _night_warning_panel != null:
		_night_warning_panel.visible = false
	_hide_bonus_objective()
	call_deferred("_bind_level_progress")
	call_deferred("_bind_boss_director")
	if _boss_health_panel != null:
		_boss_health_panel.visible = false
	if _safe_chip != null:
		_safe_chip.visible = false
	if _try_again_button != null:
		_try_again_button.pressed.connect(_on_try_again_pressed)
	if _restart_button != null:
		_restart_button.pressed.connect(_on_restart_pressed)
		_restart_button.text = "New game"
	if _main_menu_button != null:
		_main_menu_button.pressed.connect(_on_main_menu_pressed)
	if _day_label != null:
		_day_label.visible = false
	if _death_buttons != null:
		_death_buttons.visible = false
	if _fail_fade != null:
		_fail_fade.visible = false
		_fail_fade.color = Color(0, 0, 0, 0)
		_fail_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fail_fade.z_index = 100
	if _laser_hit_hue != null:
		var edge_flash := ShaderMaterial.new()
		edge_flash.shader = preload("res://shaders/flight_damage.gdshader")
		_laser_hit_hue.material = edge_flash
		_laser_hit_hue.visible = false
		_laser_hit_hue.color = Color(DAMAGE_FLASH_COLOR.r, DAMAGE_FLASH_COLOR.g, DAMAGE_FLASH_COLOR.b, 0.0)
		_laser_hit_hue.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_laser_hit_hue.z_index = -1
	call_deferred("_connect_weapon_tray")
	if _stopped_overlay != null:
		_stopped_overlay.z_index = 101
	_fail_overlay_style = StyleBoxEmpty.new()
	if _rig != null:
		_health = _rig.get_node_or_null("PlayerHealth") as PlayerHealth
	if _health != null and _player != null:
		_projection.bind_health(_health)
		var bar := _player.get_node_or_null("PlayerHealthBar") as PlayerHealthBar
		if bar != null:
			bar.set_projected(true)
	if _sail_chip != null:
		_sail_chip.visible = false
	_lock_eon_tracker_layout()


func _connect_weapon_tray() -> void:
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	if state != null:
		state.weapons_changed.connect(_readouts.set_loadout.bind(state))
		_readouts.set_loadout(state)
		state.upgrades_changed.connect(_update_upgrades.bind(state))
		if _health != null:
			_health.shield_triggered.connect(_update_upgrades.bind(state))
		_update_upgrades(state)


func _update_instruments(delta: float) -> void:
	var ended := _player.is_run_ended()
	if ended and _readouts.visible:
		_readouts.biome_title.reset()
	_readouts.visible = not ended
	if _rig and _readouts.visible:
		_location_timer -= delta
		if _location_timer <= 0.0:
			_location_timer = 0.1
			var terrain := _rig.get_terrain_manager()
			if terrain:
				var point := terrain.to_local(_tracking_position())
				_readouts.biome_title.observe(terrain.biome_location(point), terrain.biome_visit_index(point))
	# The thruster gets sunlight first. Only the surplus goes to the battery.
	var target := FlightProjection.ChargeTarget.NONE
	if _player.is_solar_charging():
		target = (FlightProjection.ChargeTarget.BATTERY if _player.get_charge_ratio() >= 1.0
				else FlightProjection.ChargeTarget.BOOST)
	_readouts.set_battery(_player.get_battery_ratio(), target == FlightProjection.ChargeTarget.BATTERY, delta)
	if _health != null:
		_projection.update_flight(_player, _camera, delta, target, _readouts.charge_icon_alpha)


func _lock_eon_tracker_layout() -> void:
	if _eon_tracker == null:
		return
	# Bottom-center; fixed offsets so soft retry
	# and overlay visibility cannot shove this into the compass.
	_eon_tracker.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_eon_tracker.anchor_left = 0.5
	_eon_tracker.anchor_right = 0.5
	_eon_tracker.anchor_top = 1.0
	_eon_tracker.anchor_bottom = 1.0
	_eon_tracker.offset_left = -100.0
	_eon_tracker.offset_right = 100.0
	_eon_tracker.offset_top = -64.0
	_eon_tracker.offset_bottom = -28.0
	_eon_tracker.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_eon_tracker.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_eon_tracker.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw_embers(canvas: ColorRect) -> void:
	var reduced: bool = GameSettings.preferences.get("reduced",false)
	var clock := 0.0 if reduced else Time.get_ticks_msec() * 0.001
	for i in 86:
		var t := fmod(i * 0.618 + clock * (0.05 + i % 4 * 0.01),1.0)
		var side := 1 if i % 2 == 0 else -1
		var x := canvas.size.x * 0.5 + side * (620 + i * 67 % 315 + sin(t * 9 + i) * 24)
		var p := Vector2(x,canvas.size.y * (1 - t))
		canvas.draw_line(p,p + Vector2(2,5),Color(1.0,0.49,0.16,sin(t*PI)*0.75),2,true)
	for side in [-1,1]:
		var corner := Vector2(canvas.size.x * 0.5 + side * 725,canvas.size.y - 100)
		var bronze := Color("b07152")
		canvas.draw_polyline(PackedVector2Array([corner - Vector2(124*side,0),corner,
			corner + Vector2(32*side,-32),corner + Vector2(32*side,-196)]),bronze,3,true)
		canvas.draw_line(corner + Vector2(32*side,-213),corner + Vector2(32*side,-309),bronze,2,true)


func _process(delta: float) -> void:
	if _player == null and _rig != null:
		_player = _rig.get_node_or_null("Glider") as GliderPlayer
	if _player == null:
		return

	_update_landing_feedback()
	_update_aim_chip(delta)
	_update_compass()
	_update_outpost_board()
	_update_night_warning(delta)
	_update_bonus_radar(delta)
	_update_safe_chip(delta)
	_update_eon_tracker()
	_update_instruments(delta)

	var show_death_overlay := _is_death_overlay_active()
	if not show_death_overlay:
		_death_board_populated = false
	if show_death_overlay:
		_stopped_overlay.visible = true
		_update_death_overlay()
	elif _player.is_run_ended() and _player.get_end_reason() != "death":
		_hide_fail_fade()
		_stopped_overlay.visible = true
		_update_stopped_overlay()
	elif _player.is_run_ended() and _player.get_end_reason() == "death":
		if _director != null and _director.death_fade_active:
			_start_fail_fade()
		else:
			_hide_fail_fade()
		_stopped_overlay.visible = false
	else:
		_hide_fail_fade()
		_stopped_overlay.visible = false


func _is_death_overlay_active() -> bool:
	return (
		_player.is_run_ended()
		and _player.get_end_reason() == "death"
		and _director != null
		and _director.awaiting_death_choice
	)


func _on_integrity_changed(_value: int) -> void:
	_refresh_mission()


func _on_run_started() -> void:
	_death_board_populated = false
	_refresh_mission()


func _on_attempt_started() -> void:
	_projection.reset_motion()
	_readouts.biome_title.reset()
	_location_timer = 0.0
	_refresh_mission()
	_clear_bonus_radar_pings()
	_bind_level_progress()
	_arm_bonus_radar_for_level(_current_level())
	_hide_boss_health_bar()


func _on_objective_changed(_text: String) -> void:
	_refresh_mission()


func _refresh_mission() -> void:
	# Integrity persists across retries, but the tower only matters while carrying E.O.N.
	var integrity := _director.integrity if _director.has_collected_eon() else -1
	if _director.is_awaiting_eon():
		_readouts.set_mission(_director.get_objective_text().to_upper(), integrity)
	else:
		_readouts.set_mission("GET TO UPGRADE TOWER %02d" % _director.next_upgrade_tower_label.to_int(), integrity)


func _update_eon_tracker() -> void:
	if _eon_tracker == null or _eon_tracker_label == null or _director == null:
		return
	var track_pos := _tracking_position()
	var should_show_tracker := _director.should_show_eon_tracker(track_pos)
	if should_show_tracker and not _eon_tracker.visible:
		_lock_eon_tracker_layout()
	_eon_tracker.visible = should_show_tracker
	if not should_show_tracker:
		if _compass_bar != null:
			_compass_bar.set_eon_bearing(NAN)
		return
	var eon_dist := _director.get_eon_distance(track_pos)
	_eon_tracker_label.text = "E.O.N  %s" % MathUtil.format_distance_m(eon_dist)


func _update_death_overlay() -> void:
	if _rig != null:
		_rig.release_look_mouse()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_start_fail_fade()
	if _stopped_overlay != null:
		_stopped_overlay.add_theme_stylebox_override("panel", _fail_overlay_style)
	var can_retry := _director != null and _director.can_try_again()
	_sunset.show()
	_sunset.get_child(0).queue_redraw()
	var flavor := "MISSION FAILED" if can_retry else "MISSION FAILED  /  E.O.N. LOST"
	if _death_stats_panel != null:
		_death_stats_panel.set_flavor_text(flavor)
		if not _death_board_populated:
			var terrain := get_tree().get_first_node_in_group("terrain_manager") as TerrainManager
			var upgrade_state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
			var damage_stats := get_tree().get_first_node_in_group("run_damage_stats") as RunDamageStatsScript
			_death_stats_panel.populate(_director, terrain, upgrade_state, damage_stats)
			_death_board_populated = true
			$StoppedOverlay/Margin/VBox/Scroll.scroll_vertical = 0
	if _stopped_distance != null:
		_stopped_distance.visible = false
	if _stopped_summary != null:
		_stopped_summary.visible = false
	if _death_buttons != null:
		_death_buttons.visible = true
	if _try_again_button != null:
		_try_again_button.visible = true
		_try_again_button.disabled = not can_retry
		if can_retry and _director != null:
			var pct := int(round(_director.next_try_again_bonus() * 100.0))
			if pct > 0:
				_try_again_button.text = "Try again (+%d%% difficulty)" % pct
			else:
				_try_again_button.text = "Try again"
		else:
			_try_again_button.text = "Try again"
		_try_again_button.modulate = (
			Color(1, 1, 1, 1) if can_retry else Color(0.55, 0.55, 0.55, 0.85)
		)
	if _restart_button != null:
		_restart_button.text = "New game"
		_restart_button.disabled = false
		_restart_button.modulate = Color(1, 1, 1, 1)


func _start_fail_fade() -> void:
	if _fail_fade == null or _fail_fade_active:
		return
	_fail_fade_active = true
	_fail_fade.visible = true
	_fail_fade.color = Color(0, 0, 0, 0)
	if _fail_fade_tween != null:
		_fail_fade_tween.kill()
	_fail_fade_tween = create_tween()
	_fail_fade_tween.tween_property(_fail_fade, "color:a", 1.0, 0.5)


func _hide_fail_fade() -> void:
	_fail_fade_active = false
	if _fail_fade_tween != null:
		_fail_fade_tween.kill()
		_fail_fade_tween = null
	if _fail_fade != null:
		_fail_fade.visible = false
		_fail_fade.color = Color(0, 0, 0, 0)


func _on_try_again_pressed() -> void:
	if _director != null and _director.awaiting_death_choice and _director.can_try_again():
		_menu_audio.play(&"retry")
	# Clear the black fail fade before resetting lighting so dawn isn't
	# revealed from under a night-tinted death screen.
	_hide_fail_fade()
	if _stopped_overlay != null:
		_stopped_overlay.visible = false
	if _director != null:
		_director.request_try_again()


func _on_restart_pressed() -> void:
	if _director != null:
		_menu_audio.play(&"confirm")
		_director.request_restart()


func _on_main_menu_pressed() -> void:
	if _director != null:
		_menu_audio.play(&"back")
		_director.request_main_menu()


func _on_night_warning() -> void:
	if _night_warning_panel == null:
		return
	if _night_warning_label != null:
		_night_warning_label.text = NightSurvival.NIGHT_WARNING_TEXT
	_night_warning_panel.visible = true
	_layout_night_warning()
	_night_warning_timer = 3.0


func _layout_night_warning() -> void:
	if not _night_warning_panel.visible:
		return
	# Fit one line after the font and HUD scale are known. A wrapping label
	# can otherwise reserve a full row for every word during its first layout.
	var panel := _night_warning_panel
	var screen := get_viewport().get_visible_rect().size
	panel.reset_size()
	var fit := minf(1.0, (screen.x - 32.0) / maxf(panel.size.x, 1.0))
	panel.scale = Vector2.ONE * fit
	panel.position = Vector2((screen.x - panel.size.x * fit) * 0.5, $TopCenter.get_rect().end.y + 8.0).round()


func _clear_night_warning() -> void:
	_night_warning_timer = 0.0
	if _night_warning_panel != null:
		_night_warning_panel.visible = false


func _update_night_warning(delta: float) -> void:
	if _night_warning_timer <= 0.0:
		if _night_warning_panel != null:
			_night_warning_panel.visible = false
		return
	_night_warning_timer = maxf(_night_warning_timer - delta, 0.0)
	if _night_warning_timer <= 0.0:
		_clear_night_warning()


func _on_level_changed(level: int) -> void:
	_arm_bonus_radar_for_level(level)


func _bind_level_progress() -> void:
	if _level_progress != null and is_instance_valid(_level_progress):
		return
	var progress := get_tree().get_first_node_in_group("level_progress")
	if progress == null or not progress.has_signal("level_changed"):
		return
	_level_progress = progress
	if not progress.level_changed.is_connected(_on_level_changed):
		progress.level_changed.connect(_on_level_changed)
	_arm_bonus_radar_for_level(_current_level())


func _bind_boss_director() -> void:
	var director := get_tree().get_first_node_in_group("boss_director")
	if director == null:
		return
	_boss_director = director
	if director.has_signal("boss_spawned") and not director.boss_spawned.is_connected(_on_boss_spawned):
		director.boss_spawned.connect(_on_boss_spawned)
	if director.has_signal("boss_health_changed") and not director.boss_health_changed.is_connected(_on_boss_health_changed):
		director.boss_health_changed.connect(_on_boss_health_changed)
	if director.has_signal("boss_despawned") and not director.boss_despawned.is_connected(_on_boss_despawned):
		director.boss_despawned.connect(_on_boss_despawned)
	if director.has_method("living_boss"):
		var living: Variant = director.call("living_boss")
		if living != null and living is SwarmPill:
			var boss := living as SwarmPill
			_show_boss_health_bar(boss.get_health(), boss.get_max_health())


func _on_boss_spawned(boss: Node) -> void:
	if boss != null and boss.has_method("get_health") and boss.has_method("get_max_health"):
		_show_boss_health_bar(int(boss.call("get_health")), int(boss.call("get_max_health")))


func _on_boss_health_changed(current: int, max_hp: int) -> void:
	_show_boss_health_bar(current, max_hp)


func _on_boss_despawned() -> void:
	_hide_boss_health_bar()


func _show_boss_health_bar(current: int, max_hp: int) -> void:
	if _boss_health_panel == null or _boss_health_bar == null:
		return
	var cap := maxi(max_hp, 1)
	_boss_health_bar.max_value = float(cap)
	_boss_health_bar.value = float(clampi(current, 0, cap))
	if _boss_health_label != null:
		_boss_health_label.text = "SUN EATER  %d / %d" % [maxi(current, 0), cap]
	_boss_health_panel.visible = current > 0


func _hide_boss_health_bar() -> void:
	if _boss_health_panel != null:
		_boss_health_panel.visible = false


func _current_level() -> int:
	if _level_progress != null and is_instance_valid(_level_progress) and _level_progress.has_method("get_current_level"):
		return int(_level_progress.get_current_level())
	return 0


func _clear_bonus_radar_pings() -> void:
	_bonus_radar_pinged.clear()
	_bonus_radar_pending_level = 0
	_bonus_radar_delay = 0.0
	_bonus_radar_entry = {}
	_hide_bonus_objective()
	_clear_bonus_radar()


func _clear_bonus_radar() -> void:
	_bonus_radar_phase = RADAR_IDLE
	bonus_radar_changed.emit(RADAR_IDLE, false)
	_bonus_radar_phase_t = 0.0
	if _bonus_objective_index < 0:
		_radar.hide()


func _arm_bonus_radar_for_level(level: int) -> void:
	_bonus_radar_pending_level = 0
	_bonus_radar_delay = 0.0
	if level < BonusTowerPlanner.MIN_LEVEL:
		return
	if _bonus_radar_pinged.get(level, false):
		return
	if _bonus_radar_info_for_level(level).is_empty():
		return
	_bonus_radar_pending_level = level
	_bonus_radar_delay = BONUS_RADAR_DELAY_SEC


func _update_bonus_radar(delta: float) -> void:
	_bind_level_progress()
	_update_bonus_objective_visit()
	if _bonus_radar_delay > 0.0:
		if _current_level() != _bonus_radar_pending_level:
			_bonus_radar_pending_level = 0
			_bonus_radar_delay = 0.0
		else:
			_bonus_radar_delay = maxf(_bonus_radar_delay - delta, 0.0)
			if _bonus_radar_delay <= 0.0:
				var pending := _bonus_radar_pending_level
				_bonus_radar_pending_level = 0
				if pending == _current_level():
					_try_show_bonus_radar(pending)
	if _bonus_radar_phase == RADAR_IDLE:
		return
	_bonus_radar_phase_t += delta
	match _bonus_radar_phase:
		RADAR_PING:
			if _bonus_radar_phase_t >= BONUS_RADAR_PING_SEC:
				_begin_bonus_radar_scan()
		RADAR_SCAN:
			_radar.scan(_bonus_radar_phase_t / BONUS_RADAR_SCAN_SEC)
			if _bonus_radar_phase_t >= BONUS_RADAR_SCAN_SEC:
				_bonus_radar_phase = RADAR_TYPE
				_bonus_radar_phase_t = 0.0
				_radar.report(LevelRun.world_seed(), _bonus_radar_entry, _bonus_radar_failed)
				bonus_radar_changed.emit(RADAR_TYPE, _bonus_radar_failed)
		RADAR_TYPE:
			if _bonus_radar_phase_t >= BONUS_RADAR_HOLD_SEC:
				_bonus_objective_index = int(_bonus_radar_entry["tower_index"])
				_radar.pin()
				_clear_bonus_radar()


func _begin_bonus_radar_scan() -> void:
	var level := int(_bonus_radar_entry.get("level", 0))
	_bonus_radar_failed = BonusTowerPlanner.scan_failed(LevelRun.world_seed(), level)
	_bonus_radar_phase = RADAR_SCAN
	_bonus_radar_phase_t = 0.0
	_radar.scan(0.0)
	bonus_radar_changed.emit(RADAR_SCAN, false)


func _hide_bonus_objective() -> void:
	_bonus_objective_index = -1
	_radar.hide()


func _update_bonus_objective_visit() -> void:
	if _bonus_objective_index < 0:
		return
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	if state == null:
		return
	if state.has_visited_this_life(_bonus_objective_index):
		_hide_bonus_objective()
		return
	var west_index := BonusTowerPlanner.source_level_for_index(_bonus_objective_index)
	if west_index >= 1 and state.has_visited_this_life(west_index):
		_hide_bonus_objective()
		return
	var current := _current_level()
	for later_west in range(west_index + 1, maxi(current, west_index) + 1):
		if state.has_visited_this_life(later_west):
			_hide_bonus_objective()
			return


func _try_show_bonus_radar(level: int) -> void:
	if level < BonusTowerPlanner.MIN_LEVEL:
		return
	if _bonus_radar_pinged.get(level, false):
		return
	if level != _current_level():
		return
	var info := _bonus_radar_info_for_level(level)
	if info.is_empty():
		return
	_bonus_radar_pinged[level] = true
	_bonus_radar_entry = info.duplicate()
	_hide_bonus_objective()
	_bonus_radar_failed = false
	_bonus_radar_phase = RADAR_PING
	_bonus_radar_phase_t = 0.0
	_radar.ping(bool(info["north"]))
	bonus_radar_changed.emit(RADAR_PING, false)


func _bonus_radar_info_for_level(level: int) -> Dictionary:
	var world_seed := LevelRun.world_seed()
	if world_seed < 0:
		return {}
	var entry := BonusTowerPlanner.entry_for_level(world_seed, level)
	if entry.is_empty():
		return {}
	var origin_z := 0.0
	var terrain := get_tree().get_first_node_in_group("terrain_manager") as TerrainManager
	if terrain != null:
		origin_z = terrain.run_origin.y
	for node in get_tree().get_nodes_in_group("upgrade_tower"):
		var tower := node as UpgradeTower
		if tower == null or not tower.is_bonus:
			continue
		if tower.source_level == level:
			entry["north"] = tower.global_position.z >= origin_z
			break
	return entry


func _on_night_safe_changed(is_safe: bool) -> void:
	if _safe_chip == null:
		return
	_safe_chip.visible = is_safe
	if is_safe:
		_safe_pulse_time = 0.0


func _update_safe_chip(delta: float) -> void:
	if _safe_chip == null or not _safe_chip.visible:
		return
	_safe_pulse_time += delta
	var pulse := 0.72 + 0.28 * (0.5 + 0.5 * sin(_safe_pulse_time * 2.4))
	_safe_chip.modulate = Color(1.0, 1.0, 1.0, pulse)
	if _safe_label != null:
		_safe_label.modulate = Color(0.45, 0.92, 0.55, pulse)


func _update_stopped_overlay() -> void:
	_sunset.hide()
	if _stopped_overlay != null:
		_stopped_overlay.remove_theme_stylebox_override("panel")
	if _death_stats_panel != null:
		_death_stats_panel.set_flavor_text("Stopped")
		_death_stats_panel.set_sections_visible(false)
	if _death_buttons != null:
		_death_buttons.visible = false
	if _stopped_distance != null:
		_stopped_distance.visible = true
		if _run_score != null:
			_stopped_distance.text = _run_score.format_distance()
	if _stopped_summary != null:
		_stopped_summary.visible = true
		if _expedition != null:
			_stopped_summary.text = "Score %d" % _expedition.total_score


func _update_compass() -> void:
	if _compass_bar == null:
		return
	_ensure_camera()
	if _camera == null:
		return

	var yaw := _camera.get_follow_yaw()
	_compass_bar.set_yaw(yaw)

	var track_pos := _tracking_position()

	_compass_bar.set_poi_bearing(NAN)
	_compass_bar.set_outpost_bearings(_resolve_outpost_bearings(track_pos))

	if _director != null and _director.should_show_eon_tracker(track_pos):
		_compass_bar.set_eon_bearing(_director.get_eon_bearing(track_pos))
	else:
		_compass_bar.set_eon_bearing(NAN)


func _tracking_position() -> Vector3:
	if _rig != null:
		return _rig.get_tracking_position()
	return _player.global_position


## Only the next objective tower, and only after the E.O.N. run has started.
func _resolve_outpost_bearings(track_pos: Vector3) -> Array:
	if _director == null or not _director.is_run_active():
		return []
	var tower := _find_next_objective_tower()
	if tower == null:
		return []
	var dist := MathUtil.horizontal_distance(track_pos, tower.global_position)
	if dist < 40.0:
		return []
	return [MathUtil.bearing_to(track_pos, tower.global_position)]


func _find_next_objective_tower() -> Node3D:
	if _director == null:
		return null
	var tower_n := int(_director.next_upgrade_tower_label)
	var offsets: Array[float] = LevelLayout.tower_x_offsets_from_origin()
	if tower_n < 1 or tower_n > offsets.size():
		return null
	var origin_x := _run_origin_x()
	var target_x := origin_x + offsets[tower_n - 1]
	var best: Node3D = null
	var best_dx := INF
	for node in get_tree().get_nodes_in_group("upgrade_tower"):
		var tower := node as UpgradeTower
		if tower == null or not is_instance_valid(tower) or tower.is_bonus:
			continue
		var dx := absf(tower.global_position.x - target_x)
		if dx < best_dx:
			best_dx = dx
			best = tower
	# Towers are pinned to planned X; allow small float / snap slack.
	if best == null or best_dx > 50.0:
		return null
	return best


func _run_origin_x() -> float:
	var terrain := get_tree().get_first_node_in_group("terrain_manager") as TerrainManager
	if terrain == null:
		terrain = get_tree().root.find_child("TerrainManager", true, false) as TerrainManager
	if terrain != null:
		return terrain.run_origin.x
	return 0.0


func _update_outpost_board() -> void:
	if _outpost_board == null or _outpost_board_label == null or _player == null:
		return
	var track_pos := _tracking_position()

	var ranked := WorldQueries.ranked_in_group(get_tree(), "upgrade_tower", track_pos)
	if ranked.is_empty():
		_outpost_board.visible = false
		return

	var hub := ranked[0].node as Node3D
	var hub_dist := float(ranked[0].dist)
	if hub == null or hub_dist > AntennaState.HUB_RADIUS_M:
		_outpost_board.visible = false
		return

	var neighbors := WorldQueries.ranked_in_group(
		get_tree(),
		"upgrade_tower",
		hub.global_position,
		0.0,
		hub
	)

	var lines := PackedStringArray()
	for i in mini(3, neighbors.size()):
		var entry: Dictionary = neighbors[i]
		lines.append("%s  %s" % [
			_bearing_to_compass_label(float(entry.bearing)),
			MathUtil.format_distance_m(float(entry.dist)),
		])
	_outpost_board_label.text = "\n".join(lines)
	_outpost_board.visible = true


func _bearing_to_compass_label(bearing_rad: float) -> String:
	var deg := int(roundf(rad_to_deg(wrapf(bearing_rad, 0.0, TAU)))) % 360
	var dirs := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var idx := int(roundf(float(deg) / 45.0)) % 8
	return dirs[idx]


func _update_landing_feedback() -> void:
	if _sail_chip == null or _sail_label == null or _player == null:
		return

	var feedback: Dictionary = _player.get_landing_feedback()
	if feedback.get("timer", 0.0) <= 0.01:
		_sail_chip.visible = false
		return

	# SailChip nodes host landing feedback (e.g. HEAVY on steep falls) in the HUD scene.
	_sail_chip.visible = true
	_sail_label.text = feedback.get("label", "")
	_sail_label.remove_theme_color_override("font_color")


func _connect_controls_shortcut() -> void:
	var menu := PauseMenu.find_menu(get_tree())
	if menu != null:
		_controls_shortcut.pressed.connect(menu.show_controls)
		_controls_shortcut.show()


func _position_flight_prompts() -> void:
	var screen := get_viewport().get_visible_rect().size
	var unit := minf(screen.x / 1280.0, screen.y / 720.0)
	var scale_factor := unit * float(GameSettings.preferences.get("hud_size", 100)) / 100.0
	var button := _controls_shortcut
	var inset := Readouts.INSET * unit
	var row_y := screen.y - inset.y
	if _readouts.weapons_wrap(inset.x, scale_factor):
		row_y -= Readouts.WeaponReadout.SLOT.y * scale_factor
	var tray_top := row_y + Readouts.WeaponReadout.ICON_RECT.position.y * scale_factor
	button.scale = Vector2.ONE * scale_factor
	button.position = Vector2(inset.x, tray_top - (button.size.y + 6.0) * scale_factor)
	_aim_chip.scale = button.scale
	_aim_chip.position = button.position - Vector2(0.0, (PROMPT_HEIGHT + 2.0) * scale_factor)


func _draw_flight_prompt(row: Control) -> void:
	var shortcut := row == _controls_shortcut
	var keys := _controls_keys if shortcut else _aim_keys
	var caption := SHORTCUT_CAPTION if shortcut else AIM_CAPTION
	var active := shortcut and (_controls_shortcut.is_hovered() or _controls_shortcut.is_pressed())
	var ink := HUD_STYLE.ICE if active else Color("fff1d8e8")
	var cap := StyleBoxFlat.new()
	cap.bg_color = Color("12293bef") if active else Color("091426a8")
	cap.border_color = Color(ink, 0.9 if active else 0.65)
	cap.set_border_width_all(1)
	cap.set_corner_radius_all(4)
	var x := 0.0
	for i in keys.size():
		if i > 0:
			row.draw_line(Vector2(x + 5, 18), Vector2(x + 10, 8), Color(ink, 0.55), 1.0, true)
			x += KEY_SEPARATOR_WIDTH
		var width := _key_widths[i]
		row.draw_style_box(cap, Rect2(x, 3, width, 20))
		row.draw_string(HUD_STYLE.FONT, Vector2(x, 18), keys[i],
				HORIZONTAL_ALIGNMENT_CENTER, width, PROMPT_FONT_SIZE, ink,
				TextServer.JUSTIFICATION_NONE, TextServer.DIRECTION_AUTO, TextServer.ORIENTATION_HORIZONTAL, 2.0)
		x += width
	var at := Vector2(x + 9.0, 18)
	row.draw_string_outline(HUD_STYLE.FONT, at, caption, HORIZONTAL_ALIGNMENT_LEFT,
			-1, PROMPT_FONT_SIZE, 3, Color("09142680"))
	HUD_STYLE.instrument(row, at, caption, PROMPT_FONT_SIZE, ink)


func _prompt_text_width(text: String) -> float:
	return HUD_STYLE.FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, PROMPT_FONT_SIZE).x


func update_input_prompts() -> void:
	_controls_keys = PackedStringArray([Pad.prompt(&"show_controls", false)])
	_aim_keys = PackedStringArray([Pad.prompt(&"aim", false)])
	if Pad.device >= 0 or not Input.get_connected_joypads().is_empty():
		_controls_keys.append(Pad.prompt(&"show_controls", true))
		_aim_keys.append(Pad.prompt(&"aim", true))
	_controls_shortcut.accessibility_name = "Controls  " + " / ".join(_controls_keys)
	_aim_chip.accessibility_name = "Hold to aim  " + " / ".join(_aim_keys)
	if _aim_keys[0] == "Right-click":
		_aim_keys[0] = "RMB"
	# The two rows share key widths so the captions align even after rebinding.
	_key_widths.clear()
	var total := 14.0 + KEY_SEPARATOR_WIDTH * (_controls_keys.size() - 1)
	for i in _controls_keys.size():
		var text_width := maxf(_prompt_text_width(_controls_keys[i]), _prompt_text_width(_aim_keys[i]))
		var width := maxf(30.0, text_width + 12.0)
		_key_widths.append(width)
		total += width
	_controls_shortcut.size = Vector2(total + _prompt_text_width(SHORTCUT_CAPTION), PROMPT_HEIGHT)
	_aim_chip.size = Vector2(total + _prompt_text_width(AIM_CAPTION), PROMPT_HEIGHT)
	_controls_shortcut.queue_redraw()
	_aim_chip.queue_redraw()
	_position_flight_prompts()


func _update_aim_chip(delta: float) -> void:
	var aiming := _rig != null and _rig.is_weapon_aiming()
	_aim_hint_left = 0.0 if aiming else maxf(0.0, _aim_hint_left - delta)
	_aim_chip.visible = _aim_hint_left > 0.0 and _director != null and not _director.has_collected_eon()
	_aim_active = aiming
	_update_aim_lock_reticles(_rig != null and _rig.should_show_player_reticle(), aiming, delta)


func _update_manual_aim(active: bool, playing: bool, delta: float) -> void:
	# Camera aim and auto-fire can show the same brackets without a button
	# press. Track the hold across physics and render frames, even on an empty sky.
	var pressed := Input.is_action_pressed(&"aim")
	if active and pressed:
		if _manual_aim_sec == 0.0:
			aim_engaged.emit()
		_manual_aim_sec += delta
	elif _manual_aim_sec > 0.0:
		_manual_aim_sec = 0.0
		_lock_linger = 0.0
		if playing and not pressed and _rig != null and _rig.is_look_input_enabled():
			aim_released.emit()


func _update_aim_lock_reticles(show_reticle: bool, aiming: bool, delta: float) -> void:
	if _rig:
		_rig.stick_aim_scale = 1.0
	if not show_reticle and not _aim_reticle_layer.visible:
		return
	_ensure_camera()
	var playing := _camera != null and visible and (_player == null or not _player.is_run_ended())
	var enabled := show_reticle and playing
	_update_manual_aim(enabled and aiming, playing, delta)
	if enabled != is_in_group(WeaponTargeting.RETICLE_OBSERVERS):
		if enabled:
			add_to_group(WeaponTargeting.RETICLE_OBSERVERS)
		else:
			remove_from_group(WeaponTargeting.RETICLE_OBSERVERS)
	var active := enabled
	if enabled:
		var locks := _collect_aim_lock_targets() if aiming else _collect_fired_targets()
		for target in locks:
			_bracket_for(target, aiming).tracked = true
	if _aim_reticle_pool.is_empty():
		_aim_reticle_layer.visible = active
		return
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	var pixels := _aim_reticle_layer.get_viewport_transform().get_scale()
	var locked := false
	var assist := Pad.device >= 0 and Pad.assist and _manual_aim_sec > 0.0 and _rig != null
	var center := _aim_reticle_layer.get_viewport_rect().size * 0.5 if assist else Vector2.ZERO
	for marker in _aim_reticle_pool:
		if marker.target_id == 0:
			continue
		if not playing:
			marker.release()
		else:
			if not enabled:
				marker.tracked = false
			marker.advance(_camera, delta, aiming, reduced, pixels)
			if _manual_aim_sec >= AimBracket.LOCK_SEC and (assist or not locked) and marker.has_visible_lock():
				locked = true
				if assist:
					# Only slow the stick near an existing visible lock. Never pull or snap the camera.
					var offset := center.distance_to(marker.position) / maxf(center.y, 1.0)
					var scale_factor := lerpf(0.68, 1.0, smoothstep(0.04, 0.24, offset))
					_rig.stick_aim_scale = minf(_rig.stick_aim_scale, scale_factor)
			active = active or marker.target_id != 0
	_aim_reticle_layer.visible = active
	# Treat simultaneous locks and rapid handoffs within a swarm as one cue.
	if locked:
		if _lock_linger <= 0.0:
			aim_locked.emit()
		_lock_linger = AIM_LOCK_REARM_SEC
	elif _lock_linger > 0.0:
		_lock_linger = maxf(0.0, _lock_linger - delta)


## Watch for a hit before the shot is polled. Only current locks stay marked.
func watch_primary_shot(target: Node3D) -> void:
	if target.get_viewport() == get_viewport():
		_bracket_for(target, _aim_active).tracked = true


func _bracket_for(target: Node3D, aiming: bool) -> AimBracket:
	# Pooled slots follow identity, so reordering a volley never moves a
	# hit flash to another enemy. Fading slots keep their last world point.
	var id := target.get_instance_id()
	var available: AimBracket
	for marker in _aim_reticle_pool:
		if marker.target_id == id:
			return marker
		if marker.target_id == 0:
			available = marker
	if available == null:
		available = AimBracket.new()
		_aim_reticle_layer.add_child(available)
		_aim_reticle_pool.append(available)
	available.acquire(target, aiming)
	return available


func _collect_fired_targets() -> Array[Node3D]:
	var targets: Array[Node3D] = []
	var shots: Array[Node3D] = []
	for source in get_tree().get_nodes_in_group(WeaponTargeting.RETICLE_SOURCES):
		if source.is_queued_for_deletion():
			continue
		source.call("append_reticle_targets", shots)
	for target in shots:
		if not is_instance_valid(target) or target.is_queued_for_deletion():
			continue
		if target is SwarmPill and not target.is_alive():
			continue
		if not targets.has(target):
			targets.append(target)
	return targets


func _collect_aim_lock_targets() -> Array[Node3D]:
	var out: Array[Node3D] = []
	if _rig == null:
		return out
	var seen: Dictionary = {}
	for path in ["AutoRifle", "AutoLaser", "AutoTesla", "AutoRocket", "AutoShotgun"]:
		var weapon := _rig.get_node_or_null(path)
		if weapon == null or not weapon.has_method("preview_lock"):
			continue
		var lock := weapon.call("preview_lock") as Node3D
		if lock == null or not is_instance_valid(lock):
			continue
		var id := lock.get_instance_id()
		if seen.has(id):
			continue
		seen[id] = true
		out.append(lock)
	return out


func _ensure_camera() -> void:
	if _camera != null:
		return
	if _rig == null:
		return
	_camera = _rig.get_node_or_null("Glider/GliderCamera") as GliderCamera
	if _camera == null:
		_camera = _rig.get_node_or_null("Glider/Camera3D") as GliderCamera


func visible_aim_lock_reticle_count() -> int:
	var n := 0
	for marker in _aim_reticle_pool:
		if marker.visible:
			n += 1
	return n


func _update_upgrades(state: RunUpgradeState) -> void:
	# Use the pause report's stacked totals. Build rows only when rewards change.
	var permanent := 0
	for entry in state.death_upgrade_summary():
		_set_upgrade_row(_permanent_rows, permanent, entry.icon, entry.label, HUD_STYLE.WHITE)
		permanent += 1
	for id in state.permanent_reward_ids():
		var text := "%s +%d%%" % [String(id).capitalize(), state.permanent_bonuses[id]]
		_set_upgrade_row(_permanent_rows, permanent, state.keep_going_rewards.icon_for(id),
			text, HUD_STYLE.ICE, HUD_STYLE.ICE)
		permanent += 1
	_permanent_rows.columns = 2 if permanent > 11 else 1
	_show_upgrade_rows(_permanent_rows, %PermanentTitle, permanent)

	var temporary := 0
	for id in state.temporary_tiers:
		if id == &"shield" and state.shield_charges == 0:
			continue
		_set_temporary_row(temporary, state, id)
		temporary += 1
	_show_upgrade_rows(_temporary_rows, %TemporaryTitle, temporary)
	_upgrade_panel.visible = permanent + temporary > 0


func _show_upgrade_rows(rows: Container, title: Label, count: int) -> void:
	for i in range(count, rows.get_child_count()):
		rows.get_child(i).hide()
	rows.visible = count > 0
	title.visible = count > 0


func _set_upgrade_row(rows: Container, index: int, texture: Texture2D, text: String,
		color: Color, tint := Color.WHITE) -> void:
	# Reuse the controls as effects expire or move up a row.
	if index == rows.get_child_count():
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 8)
		var image := TextureRect.new()
		image.custom_minimum_size = Vector2(24, 24)
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(image)
		var caption := Label.new()
		var factor := float(GameSettings.preferences.get("hud_size", 100)) / 100.0
		caption.set_meta("hud_base_size", 18)
		HUD_STYLE.lettering(caption, roundi(18 * factor), color)
		row.add_child(caption)
		rows.add_child(row)
	var line := rows.get_child(index) as HBoxContainer
	var icon := line.get_child(0) as TextureRect
	var label := line.get_child(1) as Label
	icon.texture = texture
	icon.modulate = tint
	label.add_theme_color_override("font_color", color)
	label.text = text
	line.show()


func _set_temporary_row(index: int, state: RunUpgradeState, id: StringName) -> void:
	var tier := state.temporary_tiers[id]
	var reward := id
	var text: String
	var color := HUD_STYLE.GOLD
	match id:
		&"shield":
			reward = KeepGoingRewards.SHIELD_IDS[tier]
			text = "Shockwave Shield   ×%d" % state.shield_charges
			color = HUD_STYLE.ICE
		&"wild":
			reward = KeepGoingRewards.WILD_IDS[tier]
			text = "Wild Regen +%d HP/3s" % state.wild_regen_hp
			color = Color("80fba5")
		_:
			text = state.combat_bonus.hud_text(id)
	var texture: Texture2D = state.keep_going_rewards.icon_for(reward)
	var tint: Color = KeepGoingRewards.TIER_COLORS[tier] if texture is AtlasTexture else Color.WHITE
	_set_upgrade_row(_temporary_rows, index, texture, "%s   ·   %s" % [text, state.duration_text(id)], color, tint)


func set_laser_target_telegraph_active(active: bool) -> void:
	if _laser_target_reticle == null:
		return
	if active:
		var anchor := _player_reticle_screen_anchor()
		_laser_target_reticle.show_telegraph()
		_laser_target_reticle.update_telegraph(0.0, 0.0, anchor.screen_pos, anchor.valid)
	else:
		_laser_target_reticle.hide_telegraph()


func update_laser_target_telegraph(elapsed: float, delta: float) -> void:
	if _laser_target_reticle == null:
		return
	var anchor := _player_reticle_screen_anchor()
	_laser_target_reticle.update_telegraph(elapsed, delta, anchor.screen_pos, anchor.valid)


func set_critical_warning(strength: float, opacity: float) -> void:
	if _laser_hit_hue == null:
		return
	_critical_pulse = opacity
	# Include the instruments in the critical grade. Ordinary hits stay behind them.
	_laser_hit_hue.z_index = 95 if strength > 0.0 else -1
	_laser_hit_hue.material.set_shader_parameter(&"desaturation", strength)
	_laser_hit_hue.material.set_shader_parameter(&"critical", opacity)
	_laser_hit_hue.visible = strength > 0.0 or _laser_hit_hue_tween != null


func play_damage_flash(amount: int) -> void:
	if _laser_hit_hue == null:
		return
	var heavy := amount >= DAMAGE_FLASH_HEAVY_THRESHOLD
	var peak_alpha := DAMAGE_FLASH_PEAK_HEAVY if heavy else DAMAGE_FLASH_PEAK_LIGHT
	if GameSettings.preferences.get("reduced", false):
		peak_alpha *= 0.45
	var fade_sec := DAMAGE_FLASH_FADE_HEAVY_SEC if heavy else DAMAGE_FLASH_FADE_LIGHT_SEC
	if _laser_hit_hue_tween != null:
		_laser_hit_hue_tween.kill()
		_laser_hit_hue_tween = null
	_laser_hit_hue.visible = true
	_laser_hit_hue.color = Color(
		DAMAGE_FLASH_COLOR.r,
		DAMAGE_FLASH_COLOR.g,
		DAMAGE_FLASH_COLOR.b,
		peak_alpha
	)
	_laser_hit_hue_tween = create_tween()
	_laser_hit_hue_tween.tween_property(
		_laser_hit_hue, "color:a", 0.0, fade_sec
	).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_laser_hit_hue_tween.finished.connect(_on_laser_hit_hue_fade_finished, CONNECT_ONE_SHOT)


func play_laser_drone_hit_hue() -> void:
	play_damage_flash(35)


func _on_laser_hit_hue_fade_finished() -> void:
	_laser_hit_hue_tween = null
	if _laser_hit_hue == null:
		return
	_laser_hit_hue.visible = _critical_pulse > 0.0
	_laser_hit_hue.color = Color(
		DAMAGE_FLASH_COLOR.r,
		DAMAGE_FLASH_COLOR.g,
		DAMAGE_FLASH_COLOR.b,
		0.0
	)


func _player_reticle_screen_anchor() -> Dictionary:
	var fallback := get_viewport().get_visible_rect().size * 0.5
	if _player == null or not is_instance_valid(_player):
		return {"screen_pos": fallback, "valid": false}
	if _camera == null and _rig != null:
		_camera = _rig.get_node_or_null("Glider/GliderCamera") as GliderCamera
		if _camera == null:
			_camera = _rig.get_node_or_null("Glider/Camera3D") as GliderCamera
	if _camera == null:
		return {"screen_pos": fallback, "valid": false}
	var world_pos := _player.get_global_transform_interpolated().origin + Vector3.UP * _camera.look_height
	if _camera.is_position_behind(world_pos):
		return {"screen_pos": fallback, "valid": false}
	return {"screen_pos": _camera.unproject_position(world_pos), "valid": true}
