class_name GliderHUD
extends CanvasLayer

const POWER_LOW_THRESHOLD := 0.20
const BONUS_RADAR_DELAY_SEC := 2.0
const BONUS_RADAR_PING_SEC := 1.0
const BONUS_RADAR_SCAN_SEC := 3.0
const BONUS_RADAR_DOT_SEC := 0.28
const BONUS_RADAR_TYPE_CPS := 40.0
const BONUS_RADAR_HOLD_SEC := 4.0
const RADAR_IDLE := 0
const RADAR_PING := 1
const RADAR_SCAN := 2
const RADAR_TYPE := 3
const RADAR_HOLD := 4
const POWER_COLOR_NORMAL := Color(0.35, 0.88, 0.95)
const POWER_COLOR_LOW := Color(0.98, 0.78, 0.18)
const POWER_COLOR_EMPTY := Color(0.85, 0.28, 0.22)
const POWER_COLOR_SOLAR := Color(0.98, 0.82, 0.28)
const POWER_COLOR_OVERHEAT := Color(0.98, 0.45, 0.18)
const BATTERY_COLOR_NORMAL := Color(0.95, 0.72, 0.28)
const BATTERY_COLOR_LOW := Color(0.98, 0.78, 0.18)
const BATTERY_COLOR_EMPTY := Color(0.85, 0.28, 0.22)

const GliderInputScript = preload("res://scripts/input/glider_input.gd")
const EonDirectorScript = preload("res://scripts/game/eon_director.gd")
const LaserTargetReticleUIScript = preload("res://scripts/ui/laser_target_reticle_ui.gd")
const DeathStatsPanelScript = preload("res://scripts/ui/death_stats_panel.gd")
const RunDamageStatsScript = preload("res://scripts/game/run_damage_stats.gd")
const AimReticleShader := preload("res://assets/vfx/shaders/aim_lock_reticle_3d.gdshader")
const AimReticleTexture := preload("res://assets/ui/player_aim_reticle.png")

const DAMAGE_FLASH_COLOR := Color(0.92, 0.1, 0.06, 1.0)
const DAMAGE_FLASH_HEAVY_THRESHOLD := 10
const DAMAGE_FLASH_PEAK_HEAVY := 0.55
const DAMAGE_FLASH_PEAK_LIGHT := 0.24
const DAMAGE_FLASH_FADE_HEAVY_SEC := 0.45
const DAMAGE_FLASH_FADE_LIGHT_SEC := 0.25
const AIM_BORDER_IDLE := Color(0.85, 0.72, 0.55, 0.35)
const AIM_BORDER_ACTIVE := Color(0.45, 0.92, 0.55, 1.0)
const AIM_BORDER_IDLE_PX := 1
const AIM_BORDER_ACTIVE_PX := 2
const AIM_RETICLE_TINT := Color(0.35, 1.15, 0.45, 0.5)
const AIM_RETICLE_GLOW := 1.6
const AIM_RETICLE_SIZE_M := 4.5
const AIM_RETICLE_LIFT_M := 0.5

@onready var _power_label: Label = %PowerLabel
@onready var _power_percent_label: Label = %PowerPercent
@onready var _boost_chip: PanelContainer = %BoostChip
@onready var _charging_label: Label = %ChargingLabel
@onready var _power_bar: ProgressBar = %PowerBar
@onready var _battery_label: Label = %BatteryLabel
@onready var _battery_bar: ProgressBar = %BatteryBar
@onready var _stopped_overlay: PanelContainer = %StoppedOverlay
@onready var _fail_fade: ColorRect = %FailFade
@onready var _laser_hit_hue: ColorRect = %LaserHitHue
@onready var _death_stats_panel: DeathStatsPanelScript = %DeathStatsPanel
@onready var _stopped_distance: Label = %StoppedDistance
@onready var _death_buttons: HBoxContainer = %DeathButtons
@onready var _try_again_button: Button = %TryAgainButton
@onready var _restart_button: Button = %RestartButton
@onready var _main_menu_button: Button = %MainMenuButton
@onready var _integrity_panel: PanelContainer = %IntegrityPanel
@onready var _integrity_bar: ProgressBar = %IntegrityBar
@onready var _integrity_label: Label = %IntegrityLabel
@onready var _kill_test_button: Button = %KillTestButton
@onready var _eon_tracker: PanelContainer = %EonTracker
@onready var _eon_tracker_label: Label = %EonTrackerLabel
@onready var _objective_panel: PanelContainer = %ObjectivePanel
@onready var _objective_label: Label = %ObjectiveLabel
@onready var _bonus_objective_title: Label = %BonusObjectiveTitle
@onready var _bonus_objective_label: Label = %BonusObjectiveLabel
@onready var _stop_chip: PanelContainer = %StopChip
@onready var _stop_label: Label = %StopLabel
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
@onready var _bonus_radar_panel: PanelContainer = %BonusRadarPanel
@onready var _bonus_radar_label: Label = %BonusRadarLabel
@onready var _safe_chip: PanelContainer = %SafeChip
@onready var _safe_label: Label = %SafeLabel
@onready var _outpost_board: PanelContainer = %OutpostBoard
@onready var _outpost_board_label: Label = %OutpostBoardLabel
@onready var _rifle_debug_panel: PanelContainer = %RifleDebugPanel
@onready var _rifle_cooldown_label: Label = %RifleCooldownLabel
@onready var _rifle_projectiles_label: Label = %RifleProjectilesLabel
@onready var _rifle_damage_label: Label = %RifleDamageLabel
@onready var _rifle_projectile_speed_label: Label = %RifleProjectileSpeedLabel
@onready var _glider_speed_label: Label = %GliderSpeedLabel
@onready var _glide_label: Label = %GlideLabel
@onready var _steering_label: Label = %SteeringLabel
@onready var _hp_regen_label: Label = %HpRegenLabel
@onready var _temporary_rows: VBoxContainer = %TemporaryRows
const HUD_STYLE := preload("res://scripts/ui/flight_hud_style.gd")
@onready var _run_bonus_label: Label = %RunBonusLabel
@onready var _health_label: Label = %HealthLabel
@onready var _luck_label: Label = %LuckLabel
@onready var _momentum_retention_label: Label = %MomentumRetentionLabel
@onready var _crit_label: Label = %CritLabel
@onready var _bounce_label: Label = %BounceLabel
@onready var _duration_label: Label = %DurationLabel
@onready var _pushback_label: Label = %PushbackLabel
@onready var _range_label: Label = %RangeLabel
@onready var _speed_panel: Panel = %SpeedPanel
@onready var _speed_label: Label = %SpeedLabel
@onready var _wind_speed_label: Label = %WindSpeedLabel
var _wind_slide := 0.0
@onready var _weapon_tray: HBoxContainer = %WeaponTray
@onready var _aim_chip: PanelContainer = %AimChip
@onready var _aim_reticle_layer: Control = %AimReticleLayer
@onready var _aim_reticle_template: TextureRect = %AimReticle
@onready var _laser_target_reticle: LaserTargetReticleUIScript = %LaserTargetReticle

var _rig: PlayerRig
@onready var _landing_tip: PanelContainer = $LandingTip
@onready var _board_chip: Label = %BoardChip
@onready var _dive_chip: Label = %DiveChip
var _ground_chip_style := HUD_STYLE.plate(Color("818891"), 12, 10)
var _air_chip_style := HUD_STYLE.plate(HUD_STYLE.ICE, 12, 10)
var _held_chip_style := HUD_STYLE.plate(AIM_BORDER_ACTIVE, 12, 10)
# A fresh run reloads the HUD. Recovering the EON also emits run_started.
var _landing_tip_shown := false
var _landing_tip_remaining := 0.0
var _landing_guide := Control.new()
var _guide_sample := {}
var _guide_delay := 0.0
var _player: GliderPlayer
var _rescue_marker_active := false
var _rescue_scale := 1.0
var _rescue_arrow := Vector2.ZERO
var _camera: GliderCamera
var _input: GliderInputScript
var _run_score: RunScore
var _expedition: ExpeditionState
var _director: EonDirectorScript
var _night_survival: NightSurvival
var _day_night: DayNightCycle
var _power_fill: StyleBoxFlat
var _battery_fill: StyleBoxFlat
var _aim_panel: StyleBoxFlat
var _aim_reticle_material: ShaderMaterial
var _aim_reticle_pool: Array[MeshInstance3D] = []
var _solar_pulse_time := 0.0
var _day_summary_timer := 0.0
var _night_warning_timer := 0.0
var _bonus_radar_delay := 0.0
var _bonus_radar_pending_level := 0
var _bonus_radar_pinged: Dictionary = {}
var _bonus_radar_phase := 0
var _bonus_radar_phase_t := 0.0
var _bonus_radar_typed := 0.0
var _bonus_radar_failed := false
var _bonus_radar_ping_line := ""
var _bonus_radar_report := ""
var _bonus_radar_entry: Dictionary = {}
var _bonus_objective_index := -1
var _level_progress: Node
var _boss_director: Node
var _safe_pulse_time := 0.0
var _fail_fade_tween: Tween
var _fail_fade_active := false
var _death_board_populated := false
var _laser_hit_hue_tween: Tween
var _fail_overlay_style: StyleBoxEmpty


const MenuUI := preload("res://scripts/ui/menu_style.gd")
var _sunset := ColorRect.new()


func apply_preferences() -> void:
	var factor := float(GameSettings.preferences.get("hud_size",100)) / 100.0
	for label in find_children("*","Label",true,false):
		if _stopped_overlay.is_ancestor_of(label):
			continue
		if not label.has_meta("hud_base_size"):
			label.set_meta("hud_base_size",label.get_theme_font_size("font_size"))
		label.add_theme_font_size_override("font_size",roundi(float(label.get_meta("hud_base_size")) * factor))


func _ready() -> void:
	add_to_group("preferences_listener")
	HUD_STYLE.apply(self)
	_ground_chip_style.bg_color = Color("20252cdb")
	_held_chip_style.border_color = AIM_BORDER_ACTIVE
	_held_chip_style.set_border_width_all(AIM_BORDER_ACTIVE_PX)
	_set_air_chip(_board_chip, false, false)
	_set_air_chip(_dive_chip, false, false)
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
		MenuUI.style(b, b == _try_again_button)
		b.custom_minimum_size = Vector2(342,72)
	_death_buttons.add_theme_constant_override("separation",22)
	$StoppedOverlay/Margin.add_theme_constant_override("margin_bottom",64)
	layer = 10
	add_to_group("glider_hud")
	_rig = get_parent() as PlayerRig
	if _rig != null:
		_player = _rig.get_node_or_null("Glider") as GliderPlayer
		_input = _rig.get_node_or_null("GliderInput") as GliderInputScript
		_camera = _rig.get_node_or_null("Glider/GliderCamera") as GliderCamera
		if _camera == null:
			_camera = _rig.get_node_or_null("Glider/Camera3D") as GliderCamera
	else:
		_player = get_parent() as GliderPlayer
		if _player != null:
			_input = _player.get_node_or_null("GliderInput") as GliderInputScript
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
		_update_integrity_panel_visibility()
	if _night_survival != null:
		_night_survival.night_warning.connect(_on_night_warning)
		_night_survival.safe_changed.connect(_on_night_safe_changed)
		_on_night_safe_changed(_night_survival.is_safe())
	_day_night = get_tree().get_first_node_in_group("day_night_cycle") as DayNightCycle
	if _day_night != null:
		_day_night.dawn.connect(_clear_night_warning)
	if _night_warning_panel != null:
		_night_warning_panel.visible = false
	if _bonus_radar_panel != null:
		_bonus_radar_panel.visible = false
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
	if _kill_test_button != null:
		_kill_test_button.pressed.connect(_on_kill_test_pressed)
	if _day_label != null:
		_day_label.visible = false
	if _death_buttons != null:
		_death_buttons.visible = false
	if _integrity_panel != null:
		_integrity_panel.visible = false
	if _fail_fade != null:
		_fail_fade.visible = false
		_fail_fade.color = Color(0, 0, 0, 0)
		_fail_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_fail_fade.z_index = 100
	if _laser_hit_hue != null:
		_laser_hit_hue.visible = false
		_laser_hit_hue.color = Color(DAMAGE_FLASH_COLOR.r, DAMAGE_FLASH_COLOR.g, DAMAGE_FLASH_COLOR.b, 0.0)
		_laser_hit_hue.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_laser_hit_hue.z_index = 95
	call_deferred("_connect_weapon_tray")
	if _stopped_overlay != null:
		_stopped_overlay.z_index = 101
	_fail_overlay_style = StyleBoxEmpty.new()
	_power_fill = _power_bar.get_theme_stylebox("fill").duplicate() as StyleBoxFlat
	_power_bar.add_theme_stylebox_override("fill", _power_fill)
	if _battery_bar != null:
		_battery_fill = _battery_bar.get_theme_stylebox("fill").duplicate() as StyleBoxFlat
		_battery_bar.add_theme_stylebox_override("fill", _battery_fill)
		if _battery_fill != null:
			_battery_fill.bg_color = BATTERY_COLOR_EMPTY
	if _aim_chip != null:
		_aim_panel = _make_aim_panel_style()
		_aim_chip.add_theme_stylebox_override("panel", _aim_panel)
	_setup_aim_reticle()
	if _stop_chip != null:
		_stop_chip.visible = false
		_stop_chip.gui_input.connect(_on_stop_chip_gui_input)
	if _sail_chip != null:
		_sail_chip.visible = false
		_sail_chip.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_sail_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sail_chip.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		_sail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sail_label.add_theme_constant_override("outline_size", 5)
		_sail_label.add_theme_color_override("font_outline_color", Color("141526e6"))
	_lock_eon_tracker_layout()
	_landing_guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_landing_guide.hide()
	add_child(_landing_guide)
	_landing_guide.draw.connect(_draw_landing_guide)
	_eon_tracker.draw.connect(_draw_rescue_marker)


func _connect_weapon_tray() -> void:
	_layout_weapon_tray_slots()
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	if state != null and not state.weapons_changed.is_connected(_refresh_weapon_tray):
		state.weapons_changed.connect(_refresh_weapon_tray)
	_refresh_weapon_tray()


func _layout_weapon_tray_slots() -> void:
	if _weapon_tray == null:
		return
	for slot in _weapon_tray.get_children():
		var icon := slot.get_node_or_null("Frame/Icon") as TextureRect
		if icon == null:
			continue
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 2)
		icon.custom_minimum_size = Vector2.ZERO
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED


func _refresh_weapon_tray() -> void:
	if _weapon_tray == null:
		return
	var owned := PackedStringArray()
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	if state != null:
		owned = state.owned_weapon_ids()
	var slots := _weapon_tray.get_children()
	for i in slots.size():
		var slot := slots[i] as Control
		if slot == null:
			continue
		var icon := slot.get_node_or_null("Frame/Icon") as TextureRect
		var name_label := slot.get_node_or_null("Name") as Label
		if i >= owned.size():
			if icon != null:
				icon.texture = null
			if name_label != null:
				name_label.text = ""
			var empty_level := slot.get_node_or_null("Level") as Label
			if empty_level != null:
				empty_level.text = ""
			continue
		var family := StringName(owned[i])
		var unlock := UpgradeCatalog.unlock_id_for(family)
		var level := 1
		if state != null:
			level = maxi(state.weapon_level(family), 1)
		if icon != null:
			icon.texture = UpgradeCatalog.icon_for_weapon_level(family, level)
		if name_label != null:
			name_label.text = UpgradeCatalog.hud_weapon_name(unlock)
		var level_label := slot.get_node_or_null("Level") as Label
		if level_label != null:
			level_label.text = "Level %d" % level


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
	if _input == null and _rig != null:
		_input = _rig.get_node_or_null("GliderInput") as GliderInputScript
	if _player == null:
		return

	_update_power_meter(delta)
	var airborne := _player.is_gliding() and not _player.is_run_ended()
	_set_air_chip(_board_chip, airborne, _player.is_manually_tilting())
	_set_air_chip(_dive_chip, airborne, _player.is_diving())
	_update_landing_tip(delta)
	_update_landing_guide(delta)
	_update_landing_feedback()
	_update_stop_chip()
	_update_aim_chip()
	_update_compass()
	_update_outpost_board()
	_update_night_warning(delta)
	_update_bonus_radar(delta)
	_update_safe_chip(delta)
	_update_integrity_bar()
	_update_eon_tracker()
	_update_speedometer(delta)
	_update_rifle_debug()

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


func _on_integrity_changed(value: int) -> void:
	_update_integrity_bar(value)
	_update_integrity_panel_visibility()


func _on_run_started() -> void:
	_death_board_populated = false
	_update_integrity_panel_visibility()


func _on_attempt_started() -> void:
	_clear_bonus_radar_pings()
	_bind_level_progress()
	_arm_bonus_radar_for_level(_current_level())
	_hide_boss_health_bar()


func _on_objective_changed(text: String) -> void:
	if _objective_label != null:
		_objective_label.text = text
	if _objective_panel != null:
		_objective_panel.visible = true
	_update_integrity_panel_visibility()


func _update_integrity_panel_visibility() -> void:
	if _integrity_panel == null:
		return
	_integrity_panel.visible = _director != null and _director.has_collected_eon()


func _update_integrity_bar(value: int = -1) -> void:
	if _integrity_bar == null:
		return
	if value < 0 and _director != null:
		value = _director.integrity
	if value < 0:
		value = 100
	var rescue := _director != null and _director.is_rescuing_eon()
	var remaining := _director.remaining_integrity() if rescue else float(value)
	_integrity_bar.value = remaining
	if _integrity_label != null:
		var percent := _director.integrity_text() if rescue else "%d%%" % value
		_integrity_label.text = "E.O.N Integrity  " + percent
	_update_integrity_panel_visibility()


func _update_eon_tracker() -> void:
	if _eon_tracker == null or _eon_tracker_label == null or _director == null:
		return
	var track_pos := _tracking_position()
	var should_show_tracker := _director.should_show_eon_tracker(track_pos)
	var camera := get_viewport().get_camera_3d()
	var rescue := should_show_tracker and _director.is_rescuing_eon() and camera != null
	if rescue != _rescue_marker_active:
		_rescue_marker_active = rescue
		_eon_tracker.queue_redraw()
	if should_show_tracker and not rescue and not _eon_tracker.visible:
		_lock_eon_tracker_layout()
	_eon_tracker.visible = should_show_tracker
	if not should_show_tracker:
		if _compass_bar != null:
			_compass_bar.set_eon_bearing(NAN)
		return
	var eon_dist := _director.get_eon_distance(track_pos)
	_eon_tracker_label.text = "E.O.N  %s" % MathUtil.format_distance_m(eon_dist)
	if rescue:
		_rescue_scale = lerpf(0.52, 1.0, smoothstep(12.0, 300.0, eon_dist))
		_place_rescue_marker(camera, _director.get_eon_position() + Vector3.UP * 0.45)


const RESCUE_LABEL_OFFSET := 40.0


func _place_rescue_marker(camera: Camera3D, target: Vector3) -> void:
	var screen := get_viewport().get_visible_rect().size
	var half_width := _eon_tracker.size.x * 0.5
	var margin := half_width + 16.0
	var arrow := Vector2.ZERO
	var point: Vector2
	if camera.is_position_behind(target):
		# A projection behind the camera would reverse the turn direction.
		arrow = Vector2.LEFT if camera.to_local(target).x < 0.0 else Vector2.RIGHT
		point = screen * 0.5 + arrow * (screen.x * 0.5 - margin)
	else:
		var projected := camera.unproject_position(target)
		var bottom := screen.y - _eon_tracker.size.y - RESCUE_LABEL_OFFSET - 24.0
		point = projected.clamp(Vector2(margin, 100.0), Vector2(screen.x - margin, bottom))
		arrow = (projected - point).normalized()
	_eon_tracker.position = point + Vector2(-half_width, RESCUE_LABEL_OFFSET)
	_rescue_arrow = arrow
	_eon_tracker.queue_redraw()


func _draw_rescue_marker() -> void:
	if not _rescue_marker_active:
		return
	var panel := _eon_tracker
	var center := Vector2(panel.size.x * 0.5, -RESCUE_LABEL_OFFSET)
	var shadow := Color("10151ed9")
	var highlight := Color.WHITE
	panel.draw_set_transform(center, 0.0, Vector2.ONE * (0.8 * _rescue_scale))
	# Draw the outline first so the crosshairs meet the ring cleanly.
	for outline in [true, false]:
		var ink := shadow if outline else highlight
		var width := 4.0 if outline else 2.0
		panel.draw_arc(Vector2.ZERO, 20.0, 0.0, TAU, 64, ink, width, true)
		for axis in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
			var inset := 1.0 if outline else 0.0
			panel.draw_line(axis * (13.0 - inset), axis * (27.0 + inset), ink, width, true)
	panel.draw_set_transform(Vector2.ZERO)
	if _rescue_arrow != Vector2.ZERO:
		var side := _rescue_arrow.orthogonal() * 7.0
		var tip := center + _rescue_arrow * 8.0
		var base := center - _rescue_arrow * 4.0
		var arrow := PackedVector2Array([base + side, tip, base - side])
		panel.draw_polyline(arrow, shadow, 5, true)
		panel.draw_polyline(arrow, highlight, 2.5, true)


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
	# Clear the black fail fade before resetting lighting so dawn isn't
	# revealed from under a night-tinted death screen.
	_hide_fail_fade()
	if _stopped_overlay != null:
		_stopped_overlay.visible = false
	if _director != null:
		_director.request_try_again()


func _on_restart_pressed() -> void:
	if _director != null:
		_director.request_restart()


func _on_main_menu_pressed() -> void:
	if _director != null:
		_director.request_main_menu()


func _on_kill_test_pressed() -> void:
	if _director != null:
		_director.kill_player_for_debug()
	elif _player != null and not _player.is_run_ended():
		_player.end_run("death")


func _update_power_meter(delta: float) -> void:
	var power_ratio := _player.get_charge_ratio()
	var overheat_ratio := _player.get_overheat_cooldown_ratio()
	var cooling_progress := 1.0 - overheat_ratio

	_power_bar.value = power_ratio * 100.0
	_power_percent_label.text = "%d%%" % int(roundf(power_ratio * 100.0))

	if _player.is_run_ended():
		_power_label.text = "STOPPED"
	elif _player.is_overheated():
		_power_label.text = "COOLING"
	else:
		_power_label.text = "Thruster Charge"

	var solar_active := _player.is_solar_charging()
	_boost_chip.visible = _player.is_boost_active() and not _player.is_run_ended()
	# Solar energy fills the thruster first, then the battery.
	_charging_label.visible = solar_active and power_ratio >= 1.0
	_update_battery_meter()

	if _power_fill == null:
		return

	if _player.is_run_ended():
		_power_fill.bg_color = POWER_COLOR_EMPTY
	elif _player.is_overheated():
		_power_fill.bg_color = POWER_COLOR_OVERHEAT.lerp(POWER_COLOR_NORMAL, cooling_progress)
	elif solar_active:
		_solar_pulse_time += delta * 4.0
		var pulse := (sin(_solar_pulse_time) + 1.0) * 0.5
		_power_fill.bg_color = POWER_COLOR_NORMAL.lerp(POWER_COLOR_SOLAR, pulse)
	elif power_ratio < POWER_LOW_THRESHOLD:
		_power_fill.bg_color = POWER_COLOR_LOW
	else:
		_power_fill.bg_color = POWER_COLOR_NORMAL


func _update_battery_meter() -> void:
	if _battery_bar == null:
		return
	var battery_ratio := _player.get_battery_ratio()
	_battery_bar.value = battery_ratio * 100.0
	if _battery_label != null:
		_battery_label.text = "Battery"
	if _battery_fill == null:
		return
	if _player.is_run_ended() or battery_ratio <= 0.0:
		_battery_fill.bg_color = BATTERY_COLOR_EMPTY
	elif battery_ratio < POWER_LOW_THRESHOLD:
		_battery_fill.bg_color = BATTERY_COLOR_LOW
	else:
		_battery_fill.bg_color = BATTERY_COLOR_NORMAL


func _on_night_warning() -> void:
	if _night_warning_panel == null:
		return
	if _night_warning_label != null:
		_night_warning_label.text = NightSurvival.NIGHT_WARNING_TEXT
	_night_warning_panel.visible = true
	_night_warning_timer = 3.0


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
	_bonus_radar_report = ""
	_bonus_radar_ping_line = ""
	_hide_bonus_objective()
	_clear_bonus_radar()


func _clear_bonus_radar() -> void:
	_bonus_radar_phase = RADAR_IDLE
	_bonus_radar_phase_t = 0.0
	_bonus_radar_typed = 0.0
	if _bonus_radar_panel != null:
		_bonus_radar_panel.visible = false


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
		if _bonus_radar_panel != null:
			_bonus_radar_panel.visible = false
		return
	_bonus_radar_phase_t += delta
	match _bonus_radar_phase:
		RADAR_PING:
			_set_bonus_radar_text(_bonus_radar_ping_line)
			if _bonus_radar_phase_t >= BONUS_RADAR_PING_SEC:
				_begin_bonus_radar_scan()
		RADAR_SCAN:
			_set_bonus_radar_text("%s\n\n%s" % [_bonus_radar_ping_line, _scanning_line(_bonus_radar_phase_t)])
			if _bonus_radar_phase_t >= BONUS_RADAR_SCAN_SEC:
				_bonus_radar_phase = RADAR_TYPE
				_bonus_radar_phase_t = 0.0
				_bonus_radar_typed = 0.0
		RADAR_TYPE:
			_bonus_radar_typed += delta * BONUS_RADAR_TYPE_CPS
			var typed_n := mini(int(_bonus_radar_typed), _bonus_radar_report.length())
			_set_bonus_radar_text("%s\n\n%s" % [_bonus_radar_ping_line, _bonus_radar_report.substr(0, typed_n)])
			if typed_n >= _bonus_radar_report.length():
				_bonus_radar_phase = RADAR_HOLD
				_bonus_radar_phase_t = 0.0
		RADAR_HOLD:
			_set_bonus_radar_text("%s\n\n%s" % [_bonus_radar_ping_line, _bonus_radar_report])
			if _bonus_radar_phase_t >= BONUS_RADAR_HOLD_SEC:
				_finish_bonus_radar_toast()


func _begin_bonus_radar_scan() -> void:
	var world_seed := LevelRun.world_seed()
	var level := int(_bonus_radar_entry.get("level", 0))
	_bonus_radar_failed = BonusTowerPlanner.scan_failed(world_seed, level)
	_bonus_radar_report = BonusTowerPlanner.scan_report_text(world_seed, _bonus_radar_entry, _bonus_radar_failed)
	_bonus_radar_phase = RADAR_SCAN
	_bonus_radar_phase_t = 0.0


func _scanning_line(elapsed: float) -> String:
	var dots := BonusTowerPlanner.scanning_dots(int(elapsed / BONUS_RADAR_DOT_SEC))
	if dots.is_empty():
		return ""
	return "Scanning %s" % dots


func _set_bonus_radar_text(text: String) -> void:
	if _bonus_radar_label == null:
		return
	_bonus_radar_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bonus_radar_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_bonus_radar_label.text = text


func _finish_bonus_radar_toast() -> void:
	_show_bonus_objective_from_scan()
	_clear_bonus_radar()


func _show_bonus_objective_from_scan() -> void:
	var north := bool(_bonus_radar_entry.get("north", true))
	var distance := BonusTowerPlanner.distance_label(int(_bonus_radar_entry.get("tier", 1)))
	var upgrades := int(_bonus_radar_entry.get("offer_count", 0))
	var text := BonusTowerPlanner.bonus_objective_text(north, distance, upgrades, _bonus_radar_failed)
	_bonus_objective_index = int(_bonus_radar_entry.get("tower_index", -1))
	if _bonus_objective_title != null:
		_bonus_objective_title.visible = true
	if _bonus_objective_label != null:
		_bonus_objective_label.text = text
		_bonus_objective_label.visible = true


func _hide_bonus_objective() -> void:
	_bonus_objective_index = -1
	if _bonus_objective_title != null:
		_bonus_objective_title.visible = false
	if _bonus_objective_label != null:
		_bonus_objective_label.visible = false
		_bonus_objective_label.text = ""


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
	_bonus_radar_ping_line = BonusTowerPlanner.radar_text(bool(info.get("north", true)))
	_bonus_radar_report = ""
	_bonus_radar_failed = false
	_bonus_radar_phase = RADAR_PING
	_bonus_radar_phase_t = 0.0
	_bonus_radar_typed = 0.0
	_set_bonus_radar_text(_bonus_radar_ping_line)
	if _bonus_radar_panel != null:
		_bonus_radar_panel.visible = true
		_bonus_radar_panel.modulate = Color.WHITE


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
	if _camera == null and _rig != null:
		_camera = _rig.get_node_or_null("Glider/GliderCamera") as GliderCamera
		if _camera == null:
			_camera = _rig.get_node_or_null("Glider/Camera3D") as GliderCamera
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


func _set_air_chip(chip: Label, airborne: bool, active: bool) -> void:
	var style := _ground_chip_style
	if airborne:
		style = _held_chip_style if active else _air_chip_style
	if chip.get_theme_stylebox("normal") == style:
		return
	chip.add_theme_stylebox_override("normal", style)
	chip.add_theme_color_override("font_color", HUD_STYLE.ICE if airborne else Color("a0a6af"))


func _update_landing_tip(delta: float) -> void:
	if _player.is_run_ended():
		_landing_tip_remaining = 0.0
		_landing_tip.hide()
		return
	if not _landing_tip_shown:
		var feedback := _player.get_landing_feedback()
		if feedback.timer > 0.0 and feedback.label in ["ROUGH", "HEAVY"]:
			_landing_tip_shown = true
			_landing_tip_remaining = 5.0
	_landing_tip.visible = _landing_tip_remaining > 0.0
	_landing_tip_remaining = maxf(0.0, _landing_tip_remaining - delta)


func _update_landing_guide(delta: float) -> void:
	if not _player.is_manually_tilting() or _player.is_run_ended():
		_landing_guide.hide()
		return
	var anchor := _player_reticle_screen_anchor()
	if not anchor.valid:
		_landing_guide.hide()
		return
	var screen := get_viewport().get_visible_rect().size
	var center: Vector2 = anchor.screen_pos
	center.x += -110.0 if center.x > screen.x * 0.7 else 110.0
	_landing_guide.position = center.clamp(Vector2(84, 44), screen - Vector2(84, 72))
	_guide_delay -= delta
	if not _landing_guide.visible or _guide_delay <= 0.0:
		_guide_delay = 0.033
		_guide_sample = _player.get_landing_guide()
		_landing_guide.show()
		_landing_guide.queue_redraw()


func _draw_landing_guide() -> void:
	var canvas := _landing_guide
	var reason: String = _guide_sample.reason
	var color := Color("65f58a") if reason.is_empty() else Color("ffca78")
	if _guide_sample.error > GliderPhysics.GOOD_ANGLE_DEG:
		color = Color("ff8275")
	var ink := Color("101420d9")
	var offset: Vector2 = _guide_sample.offset
	# Keep the dot on the tolerance ring at the perfect landing threshold.
	var radius := minf(33.0, _guide_sample.error * 12.0 / GliderPhysics.PERFECT_ANGLE_DEG)
	var dot := offset.normalized() * radius
	canvas.draw_circle(Vector2.ZERO, 40, Color("101420a8"), true, -1, true)
	canvas.draw_arc(Vector2.ZERO, 39, 0, TAU, 64, Color("ffffff88"), 1.5, true)
	for axis in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		canvas.draw_line(axis * 30, axis * 39, Color.WHITE, 2, true)
	canvas.draw_arc(Vector2.ZERO, 12, 0, TAU, 40, color, 2, true)
	canvas.draw_circle(dot, 6, ink, true, -1, true)
	canvas.draw_circle(dot, 4, Color.WHITE, true, -1, true)
	var caption := "PERFECT" if reason.is_empty() else reason
	var font := _sail_label.get_theme_font("font")
	var width := font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
	var start := Vector2(-width * 0.5, 60)
	canvas.draw_string_outline(font, start, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 5, ink)
	canvas.draw_string(font, start, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, color)


func _update_landing_feedback() -> void:
	var feedback := _player.get_landing_feedback()
	if feedback.timer <= 0.0 or _player.is_run_ended():
		_sail_chip.hide()
		return
	var anchor := _player_reticle_screen_anchor()
	if not anchor.valid:
		_sail_chip.hide()
		return
	var t: float = feedback.progress
	var screen := get_viewport().get_visible_rect().size
	var origin: Vector2 = anchor.screen_pos
	var side := -1.0 if origin.x > screen.x * 0.70 else 1.0
	var offset := Vector2(152.0 * side, -54.0)
	if not GameSettings.preferences.get("reduced", false):
		var u := 1.0 - (1.0 - t) * (1.0 - t)
		offset = Vector2(side * (36.0 + 192.0 * u), -10.0 - 56.0 * u - 72.0 * sin(PI * u))
	var caption: String = feedback.label
	var gain := snappedf(feedback.gain, 0.1)
	if caption == "PERFECT" and gain > 0.0:
		caption += " +%s m/s" % String.num(gain, 1).trim_suffix(".0")
	if _sail_label.text != caption:
		_sail_label.text = caption
		var colors := {"PERFECT": Color("65f58a"), "ROUGH": Color("ffbb80"), "HEAVY": Color("ff8275")}
		_sail_label.add_theme_color_override("font_color", colors.get(feedback.label, Color.WHITE))
		_sail_chip.reset_size()
	_sail_chip.show()
	_sail_chip.modulate.a = smoothstep(0.0, 0.04, t) * smoothstep(0.0, 0.35, feedback.timer)
	var pos := origin + offset - _sail_chip.size * 0.5
	_sail_chip.position = pos.clamp(Vector2.ONE * 12.0, screen - _sail_chip.size - Vector2.ONE * 12.0)


func _update_stop_chip() -> void:
	if _player == null or _stop_chip == null:
		return

	var speed := MathUtil.horizontal_speed(_player.velocity)
	var show_chip := (_player.is_braking() or speed > 0.8) and not _player.is_run_ended()
	_stop_chip.visible = show_chip
	if not show_chip:
		return

	_stop_label.text = "STOP"
	if _player.is_braking():
		_stop_label.add_theme_color_override("font_color", Color(0.98, 0.82, 0.45, 1))
	else:
		_stop_label.remove_theme_color_override("font_color")


func _update_aim_chip() -> void:
	var aiming := _rig != null and _rig.is_weapon_aiming()
	if _aim_panel != null:
		_apply_aim_border(aiming)
	_update_aim_lock_reticles(_rig != null and _rig.should_show_player_reticle(), aiming)


func _setup_aim_reticle() -> void:
	_aim_reticle_material = ShaderMaterial.new()
	_aim_reticle_material.shader = AimReticleShader
	_aim_reticle_material.set_shader_parameter("albedo_tex", AimReticleTexture)
	_aim_reticle_material.set_shader_parameter("color_tint", AIM_RETICLE_TINT)
	_aim_reticle_material.set_shader_parameter("glow_strength", AIM_RETICLE_GLOW)
	if _aim_reticle_layer != null:
		_aim_reticle_layer.visible = false
		_aim_reticle_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _aim_reticle_template != null:
		_aim_reticle_template.visible = false


func _update_aim_lock_reticles(show_reticle: bool, aiming: bool) -> void:
	if not show_reticle:
		_hide_aim_reticle_pool()
		return
	_ensure_camera()
	var locks := _collect_aim_lock_targets() if aiming else _collect_fired_targets()
	_ensure_aim_reticle_pool(locks.size())
	var muzzle := _aim_muzzle_origin()
	var shown := 0
	for lock in locks:
		var world_pos := WeaponTargeting.lock_point(lock, muzzle) + Vector3.UP * AIM_RETICLE_LIFT_M
		if _camera != null and _camera.is_position_behind(world_pos):
			continue
		var marker := _aim_reticle_pool[shown]
		_place_aim_reticle(marker, world_pos)
		marker.visible = true
		shown += 1
	for i in range(shown, _aim_reticle_pool.size()):
		_aim_reticle_pool[i].visible = false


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


func _aim_muzzle_origin() -> Vector3:
	if _player == null or not is_instance_valid(_player):
		return Vector3.ZERO
	return _player.global_position + Vector3.UP * AutoRifle.MUZZLE_UP_M


func _ensure_camera() -> void:
	if _camera != null:
		return
	if _rig == null:
		return
	_camera = _rig.get_node_or_null("Glider/GliderCamera") as GliderCamera
	if _camera == null:
		_camera = _rig.get_node_or_null("Glider/Camera3D") as GliderCamera


func _ensure_aim_reticle_pool(count: int) -> void:
	_ensure_camera()
	while _aim_reticle_pool.size() < count:
		_aim_reticle_pool.append(_make_aim_reticle_marker())


func _make_aim_reticle_marker() -> MeshInstance3D:
	var marker := MeshInstance3D.new()
	marker.name = "AimLockReticle3D"
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var quad := QuadMesh.new()
	quad.size = Vector2(AIM_RETICLE_SIZE_M, AIM_RETICLE_SIZE_M)
	marker.mesh = quad
	marker.material_override = _aim_reticle_material
	## Face the camera every frame via billboard flag on a StandardMaterial fallback path;
	## ShaderMaterial quads need manual facing in _place_aim_reticle.
	marker.visible = false
	var host := _aim_world_host()
	host.add_child(marker)
	return marker


func _aim_world_host() -> Node:
	if _rig != null and is_instance_valid(_rig):
		return _rig
	var tree := get_tree()
	if tree != null and tree.current_scene != null:
		return tree.current_scene
	return self


func _place_aim_reticle(marker: MeshInstance3D, world_pos: Vector3) -> void:
	var quad := marker.mesh as QuadMesh
	if quad != null:
		quad.size = Vector2(AIM_RETICLE_SIZE_M, AIM_RETICLE_SIZE_M)
	marker.global_position = world_pos
	_ensure_camera()
	if _camera == null:
		return
	var to_cam := _camera.global_position - world_pos
	if to_cam.length_squared() < 0.0001:
		return
	## QuadMesh faces +Z; looking_at aims -Z at the camera, then flip 180°.
	marker.global_basis = Basis.looking_at(to_cam, Vector3.UP).rotated(Vector3.UP, PI)


func _hide_aim_reticle_pool() -> void:
	for marker in _aim_reticle_pool:
		if marker != null and is_instance_valid(marker):
			marker.visible = false


func _clear_aim_reticle_pool() -> void:
	for marker in _aim_reticle_pool:
		if marker != null and is_instance_valid(marker):
			marker.queue_free()
	_aim_reticle_pool.clear()


func _exit_tree() -> void:
	_clear_aim_reticle_pool()


## Test helper: show/hide pooled 3D markers at explicit world positions.
func set_aim_lock_reticles_for_test(world_positions: Array) -> void:
	_setup_aim_reticle()
	if world_positions.is_empty():
		_hide_aim_reticle_pool()
		return
	_ensure_aim_reticle_pool(world_positions.size())
	for i in world_positions.size():
		var marker := _aim_reticle_pool[i]
		_place_aim_reticle(marker, world_positions[i] as Vector3)
		marker.visible = true
	for i in range(world_positions.size(), _aim_reticle_pool.size()):
		_aim_reticle_pool[i].visible = false


func visible_aim_lock_reticle_count() -> int:
	var n := 0
	for marker in _aim_reticle_pool:
		if marker != null and is_instance_valid(marker) and marker.visible:
			n += 1
	return n


func _make_aim_panel_style() -> StyleBoxFlat:
	var panel := StyleBoxFlat.new()
	panel.content_margin_left = 12.0
	panel.content_margin_top = 10.0
	panel.content_margin_right = 12.0
	panel.content_margin_bottom = 10.0
	panel.bg_color = Color("091427e8")
	panel.corner_radius_top_left = 8
	panel.corner_radius_top_right = 8
	panel.corner_radius_bottom_right = 8
	panel.corner_radius_bottom_left = 8
	_apply_aim_border_to(panel, false)
	return panel


func _apply_aim_border(aiming: bool) -> void:
	_apply_aim_border_to(_aim_panel, aiming)


static func _apply_aim_border_to(panel: StyleBoxFlat, aiming: bool) -> void:
	if panel == null:
		return
	var width := AIM_BORDER_ACTIVE_PX if aiming else AIM_BORDER_IDLE_PX
	panel.border_width_left = width
	panel.border_width_top = width
	panel.border_width_right = width
	panel.border_width_bottom = width
	panel.border_color = AIM_BORDER_ACTIVE if aiming else AIM_BORDER_IDLE


func _update_speedometer(delta: float) -> void:
	if _speed_label == null or _player == null:
		return
	var speed := MathUtil.horizontal_speed(_player.velocity)
	_speed_label.text = "%d m/s" % int(roundf(speed))
	var bonus := _player.get_active_wind_bonus()
	if not is_zero_approx(bonus):
		var amount := maxi(1, roundi(absf(bonus)))
		var caption := ("-%d m/s" if bonus < 0.0 else "+%d m/s") % amount
		if _wind_speed_label.text != caption:
			_wind_speed_label.text = caption
			_wind_speed_label.add_theme_color_override("font_color", Color("ff6767") if bonus < 0.0 else Color("65f58a"))
	elif _wind_slide == 0.0:
		return
	# Reveal the bonus inside one expanding frame while keeping the total fixed.
	_wind_slide = move_toward(_wind_slide, 0.0 if is_zero_approx(bonus) else 1.0, delta / 0.32)
	var progress := smoothstep(0.0, 1.0, _wind_slide)
	_speed_panel.size.x = _speed_label.size.x + _wind_speed_label.size.x * progress
	_wind_speed_label.modulate.a = progress
	_wind_speed_label.visible = _wind_slide > 0.0


func _update_rifle_debug() -> void:
	if _rifle_debug_panel == null:
		return
	var extras := 0
	var reduction := 0.0
	var bonus := 0.0
	var speed_bonus := 0.0
	var glider_bonus := 0.0
	var glide_bonus := 0.0
	var steering_bonus := 0.0
	var regen := 0.0
	var health_bonus := 0
	var luck := 0
	var retention := 0.0
	var crit := 0.0
	var duration := 0.0
	var pushback := 0.0
	var range_bonus := 0.0
	var bounce := 0
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	if state != null:
		extras = state.hud_extra_projectiles()
		reduction = state.hud_attack_speed_reduction()
		bonus = state.hud_damage_bonus()
		speed_bonus = state.hud_projectile_speed_bonus()
		glider_bonus = state.glider_speed_bonus
		glide_bonus = clampf(state.glide_bonus, 0.0, UpgradeCatalog.GLIDE_CAP)
		steering_bonus = clampf(state.steering_bonus, 0.0, UpgradeCatalog.STEERING_CAP)
		regen = state.health_regen_per_sec
		health_bonus = state.max_health_bonus
		luck = state.luck_bonus
		retention = clampf(state.momentum_retention, 0.0, UpgradeCatalog.MOMENTUM_RETENTION_CAP)
		crit = clampf(state.hud_crit_chance(), 0.0, UpgradeCatalog.CRIT_CAP)
		duration = state.hud_duration_bonus()
		pushback = state.hud_pushback_bonus()
		range_bonus = state.hud_range_bonus()
		bounce = state.hud_bounce_count()
	var any := false
	any = _show_upgrade_line(
		_rifle_cooldown_label,
		"Attack Speed %d%%" % int(roundf(reduction * 100.0)),
		reduction > 0.0
	) or any
	any = _show_upgrade_line(
		_rifle_projectiles_label,
		"Projectiles %d" % AutoRifle.projectile_count_for(extras),
		extras > 0
	) or any
	any = _show_upgrade_line(
		_rifle_damage_label,
		"Damage %d%%" % int(roundf(bonus * 100.0)),
		bonus > 0.0
	) or any
	any = _show_upgrade_line(
		_rifle_projectile_speed_label,
		"Projectile Speed %d%%" % int(roundf(speed_bonus * 100.0)),
		speed_bonus > 0.0
	) or any
	any = _show_upgrade_line(
		_glider_speed_label,
		"Glider Speed %d%%" % int(roundf(glider_bonus * 100.0)),
		glider_bonus > 0.0
	) or any
	any = _show_upgrade_line(
		_glide_label,
		"Glide %d%%" % int(roundf(glide_bonus * 100.0)),
		glide_bonus > 0.0
	) or any
	any = _show_upgrade_line(
		_steering_label,
		"Steering %d%%" % int(roundf(steering_bonus * 100.0)),
		steering_bonus > 0.0
	) or any
	var permanent := state.permanent_summary if state != null else ""
	any = _show_upgrade_line(_run_bonus_label, permanent, not permanent.is_empty()) or any
	any = _show_upgrade_line(
		_hp_regen_label,
		"HP Regen %s" % UpgradeCatalog.hp_regen_period_text(
			regen * UpgradeCatalog.HP_REGEN_PERIOD_SEC
		),
		regen > 0.0
	) or any
	any = _show_upgrade_line(
		_health_label,
		"Health %d" % (PlayerHealth.BASE_HEALTH + health_bonus),
		health_bonus > 0
	) or any
	any = _show_upgrade_line(_luck_label, "Luck +%d" % luck, luck > 0) or any
	any = _show_upgrade_line(
		_momentum_retention_label,
		"Momentum Retention %d%%" % int(roundf(retention * 100.0)),
		retention > 0.0
	) or any
	any = _show_upgrade_line(
		_crit_label,
		"Crit %d%%" % int(roundf(crit * 100.0)),
		crit > 0.0
	) or any
	any = _show_upgrade_line(
		_bounce_label,
		"Bounce %d" % bounce,
		bounce > 0
	) or any
	any = _show_upgrade_line(
		_duration_label,
		"Duration %d%%" % int(roundf(duration * 100.0)),
		duration > 0.0
	) or any
	any = _show_upgrade_line(
		_pushback_label,
		"Pushback %d%%" % int(roundf(pushback * 100.0)),
		pushback > 0.0
	) or any
	any = _show_upgrade_line(
		_range_label,
		"Range %d%%" % int(roundf(range_bonus * 100.0)),
		range_bonus > 0.0
	) or any
	%PermanentTitle.visible = any
	var temporary := _update_temporary_rows(state)
	%TemporaryTitle.visible = temporary
	_rifle_debug_panel.visible = any or temporary


func _update_temporary_rows(state: RunUpgradeState) -> bool:
	var count := 0
	if state != null:
		for id in state.temporary_tiers:
			if id == &"shield" and state.shield_charges == 0:
				continue
			_set_temporary_row(count, state, id)
			count += 1
	for i in range(count, _temporary_rows.get_child_count()):
		_temporary_rows.get_child(i).hide()
	_temporary_rows.visible = count > 0
	return count > 0


func _set_temporary_row(index: int, state: RunUpgradeState, id: StringName) -> void:
	# Reuse the controls as effects expire or move up a row.
	if index == _temporary_rows.get_child_count():
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 8)
		var image := TextureRect.new()
		image.custom_minimum_size = Vector2(26, 26)
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(image)
		var caption := Label.new()
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		HUD_STYLE.lettering(caption, 16, HUD_STYLE.GOLD)
		row.add_child(caption)
		_temporary_rows.add_child(row)
	var line := _temporary_rows.get_child(index) as HBoxContainer
	var icon := line.get_child(0) as TextureRect
	var label := line.get_child(1) as Label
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
	if line.get_meta("reward", &"") != reward or line.get_meta("tier", -1) != tier:
		line.set_meta("reward", reward)
		line.set_meta("tier", tier)
		icon.texture = state.keep_going_rewards.icon_for(reward)
		icon.modulate = KeepGoingRewards.TIER_COLORS[tier] if icon.texture is AtlasTexture else Color.WHITE
		label.add_theme_color_override("font_color", color)
	label.text = "%s   ·   %s" % [text, state.duration_text(id)]
	line.show()


func _show_upgrade_line(label: Label, text: String, active: bool) -> bool:
	if label == null:
		return false
	label.visible = active
	if active:
		label.text = text
	return active


func _on_stop_chip_gui_input(event: InputEvent) -> void:
	if _input == null or _stop_chip == null or not _stop_chip.is_inside_tree():
		return
	var mouse := event as InputEventMouseButton
	if mouse == null or mouse.button_index != MOUSE_BUTTON_LEFT:
		return
	_input.set_brake_ui_hold(mouse.pressed)
	_stop_chip.accept_event()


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


func play_damage_flash(amount: int) -> void:
	if _laser_hit_hue == null:
		return
	var heavy := amount >= DAMAGE_FLASH_HEAVY_THRESHOLD
	var peak_alpha := DAMAGE_FLASH_PEAK_HEAVY if heavy else DAMAGE_FLASH_PEAK_LIGHT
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
	_laser_hit_hue.visible = false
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
	var world_pos := _player.global_position + Vector3(0.0, _camera.look_height, 0.0)
	if _camera.is_position_behind(world_pos):
		return {"screen_pos": fallback, "valid": false}
	return {"screen_pos": _camera.unproject_position(world_pos), "valid": true}
