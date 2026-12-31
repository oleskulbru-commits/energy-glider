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
const AIM_LOCK_REARM_SEC := 0.35

@onready var _menu_audio := $"/root/MenuAudio" as MenuAudioPlayer
const BonusTowerReadout := preload("res://scripts/ui/bonus_tower_readout.gd")
const FlightProjection := preload("res://scripts/ui/flight_projection.gd")
const Readouts := preload("res://scripts/ui/flight_readouts.gd")

@onready var _radar: BonusTowerReadout = $FlightReadouts/BonusTower
@onready var _projection: FlightProjection = $FlightProjection
@onready var _readouts: Readouts = $FlightReadouts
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
@onready var _aim_chip: PanelContainer = %AimChip
@onready var _aim_reticle_layer: Control = %AimReticleLayer
@onready var _laser_target_reticle: LaserTargetReticleUIScript = %LaserTargetReticle

var _rig: PlayerRig
@onready var _landing_tip: PanelContainer = $LandingTip
# A fresh run reloads the HUD. Recovering the EON also emits run_started.
var _landing_tip_shown := false
var _landing_tip_remaining := 0.0
var _landing_guide := Control.new()
var _guide_sample := {}
var _guide_delay := 0.0
var _player: GliderPlayer
var _rescue_marker_active := false
@onready var _tower_pointer := Node2D.new()
var _tower_arrow := Vector2.ZERO
@onready var _tower_chime := AudioStreamPlayer.new()
var _announced_tower := 0
const TOWER_ARRIVAL_M := 40.0
var _intro_time := -1.0
const LETTER_TIME := 0.034
const LINE_PAUSE := 0.10
var _marker_time := INF
var _typed_count := 0
var _mission_target := ""
var _mission_elapsed := 0.0
const TOWER_TEXT_DELAY := 2.5
var _tower_state: RunUpgradeState
var _completed_tower := 0
var _completion_time := 0.0
@onready var _typing_tick := AudioStreamPlayer.new()
@onready var _range_ping := AudioStreamPlayer.new()
@onready var _loss_alert := AudioStreamPlayer.new()
var _rescue_scale := 1.0
var _rescue_arrow := Vector2.ZERO
var _camera: GliderCamera
var _run_score: RunScore
var _expedition: ExpeditionState
var _director: EonDirectorScript
var _night_survival: NightSurvival
var _day_night: DayNightCycle
var _health: PlayerHealth
var _aim_hint_left := 5.0
var _aim_panel: StyleBoxFlat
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
const BOSS_NAME := "SUN EATER"
enum BossMission { NONE, ACTIVE, DEFEATED }
var _boss_mission := BossMission.NONE
var _boss_completion_time := 0.0
var _safe_pulse_time := 0.0
var _fail_fade_tween: Tween
var _fail_fade_active := false
var _death_board_populated := false
var _continue_tip := PanelContainer.new()
var _abandon_prompt: ColorRect
var _abandon_message: Label
var _abandon_back: Button
var _laser_hit_hue_tween: Tween
var _critical_pulse := 0.0
var _fail_overlay_style: StyleBoxEmpty


const MenuUI := preload("res://scripts/ui/menu_style.gd")
var _sunset := ColorRect.new()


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
	$TopCenter.offset_top = 35 * unit - 8
	_radar.set_layout(unit, factor)
	# Keep the aim hint above both weapon rows, including at 140% HUD size.
	var tray_top := Readouts.INSET.y + (Readouts.WeaponReadout.SLOT.y + 18.0) * factor
	$BottomLeft.offset_top = -tray_top * unit - 62.0 * factor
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
	_typing_tick.bus = &"UI"
	_typing_tick.volume_db = -21.0
	_typing_tick.stream = _make_typing_tick()
	add_child(_typing_tick)
	_range_ping.bus = &"UI"
	_range_ping.volume_db = -18.0
	_range_ping.stream = _make_range_ping()
	add_child(_range_ping)
	_loss_alert.bus = &"UI"
	_loss_alert.volume_db = -16.0
	_loss_alert.stream = _make_loss_alert()
	add_child(_loss_alert)
	_tower_chime.bus = &"UI"
	_tower_chime.stream = _range_ping.stream
	_tower_chime.pitch_scale = 0.68
	_tower_chime.volume_db = -21.0
	add_child(_tower_chime)
	add_to_group("preferences_listener")
	HUD_STYLE.apply(self)
	get_viewport().size_changed.connect(_layout_flight_hud)
	_upgrade_panel.minimum_size_changed.connect(_layout_upgrade_panel)
	_upgrade_panel.visibility_changed.connect(_layout_upgrade_panel)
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
	_build_continue_tip()
	_build_abandon_prompt()
	$StoppedOverlay/Margin.add_theme_constant_override("margin_bottom",64)
	layer = 10
	add_to_group("glider_hud")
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
		_director.timed_integrity_lost.connect(_readouts.show_integrity_loss)
		_director.timed_integrity_lost.connect(_play_loss_alert)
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
	if _aim_chip != null:
		_aim_panel = _make_aim_panel_style()
		_aim_chip.add_theme_stylebox_override("panel", _aim_panel)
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
	_tower_pointer.draw.connect(_draw_tower_marker)
	_tower_pointer.visible = false
	add_child(_tower_pointer)


func _connect_weapon_tray() -> void:
	var state := get_tree().get_first_node_in_group("run_upgrade_state") as RunUpgradeState
	_tower_state = state
	if state != null:
		state.weapons_changed.connect(_readouts.set_loadout.bind(state))
		_readouts.set_loadout(state)
		state.upgrades_changed.connect(_update_upgrades.bind(state))
		state.tower_upgrade_chosen.connect(_on_tower_upgrade_chosen)
		if _health != null:
			_health.shield_triggered.connect(_update_upgrades.bind(state))
		_update_upgrades(state)


func _update_instruments(delta: float) -> void:
	_readouts.visible = not _player.is_run_ended()
	# The thruster gets sunlight first. Only the surplus goes to the battery.
	var solar := _player.is_solar_charging()
	var charging_battery := solar and _player.get_charge_ratio() >= 1.0
	_readouts.set_battery(_player.get_battery_ratio(), charging_battery, delta)
	if _health != null:
		_projection.update_flight(_player, _camera, delta, solar and not charging_battery)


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

	_update_landing_tip(delta)
	_update_landing_guide(delta)
	_update_landing_feedback()
	_update_aim_chip(delta)
	if _initial_pickup():
		_update_retrieval(delta, _intro_time < 0.0 and _player_started_moving())
	elif _director != null and (_director.is_run_active() or _typed_count < _mission_target.length()):
		_refresh_mission(delta)
	_update_compass(delta)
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
	_arm_bonus_radar_for_level(_current_level())


func _on_attempt_started() -> void:
	_boss_mission = BossMission.NONE
	_projection.reset_motion()
	_refresh_mission()
	_clear_bonus_radar_pings()
	_bind_level_progress()
	_arm_bonus_radar_for_level(_current_level())
	_hide_boss_health_bar()


func _on_objective_changed(_text: String) -> void:
	_refresh_mission()


func _initial_pickup() -> bool:
	return _director != null and _director.phase == EonDirectorScript.Phase.AWAITING_EON


func _play_loss_alert(_points: int) -> void:
	_loss_alert.play()


func _make_loss_alert() -> AudioStreamWAV:
	# Two descending pulses distinguish damage from the rising navigation pings.
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = 44100
	var frames := int(clip.mix_rate * 0.28)
	var samples := PackedByteArray()
	samples.resize(frames * 2)
	for i in frames:
		var t := float(i) / clip.mix_rate
		var second := t >= 0.11
		if second:
			t -= 0.11
		var duration := 0.17 if second else 0.09
		var envelope := smoothstep(0.0, 0.004, t) * (1.0 - smoothstep(0.02, duration, t))
		var phase := TAU * t * ((510.0 if second else 790.0) - 360.0 * t)
		var tone := sin(phase) + 0.18 * sin(2.0 * phase)
		samples.encode_s16(i * 2, int(25000.0 * envelope * tone))
	clip.data = samples
	return clip


func _make_range_ping() -> AudioStreamWAV:
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = 44100
	var frames := int(clip.mix_rate * 0.18)
	var samples := PackedByteArray()
	samples.resize(frames * 2)
	for i in frames:
		var t := float(i) / clip.mix_rate
		var envelope := smoothstep(0.0, 0.004, t) * exp(-28.0 * t) * (1.0 - smoothstep(0.15, 0.18, t))
		# Glide quickly up to a steady tone as the range locks in.
		var phase := TAU * (1180.0 * t - 5.0 * (1.0 - exp(-100.0 * t)))
		samples.encode_s16(i * 2, int(26000.0 * envelope * (sin(phase) + 0.15 * sin(2.0 * phase))))
	clip.data = samples
	return clip


func _make_typing_tick() -> AudioStreamWAV:
	# A short downward chirp with a quieter metallic overtone.
	var clip := AudioStreamWAV.new()
	clip.format = AudioStreamWAV.FORMAT_16_BITS
	clip.mix_rate = 44100
	var frames := int(clip.mix_rate * 0.024)
	var samples := PackedByteArray()
	samples.resize(frames * 2)
	for i in frames:
		var t := float(i) / clip.mix_rate
		var envelope := smoothstep(0.0, 0.001, t) * exp(-220.0 * t)
		var tone := sin(TAU * t * (1640.0 - 31000.0 * t)) + 0.28 * sin(TAU * 3140.0 * t)
		samples.encode_s16(i * 2, int(24000.0 * envelope * tone))
	clip.data = samples
	return clip


func _type_line(value: String, count: int, offset: int) -> String:
	var shown := mini(count, value.length())
	if offset + shown > _typed_count:
		_typed_count = offset + shown
		if shown > 0 and value[shown - 1] != " " and not _readouts._reduced:
			_typing_tick.pitch_scale = (1.0 if offset == 0 else 0.84) + (shown % 3) * 0.035
			_typing_tick.play()
	return value.left(shown) + ("_" if shown < value.length() else "")


func _tracker_ready() -> bool:
	return not _initial_pickup() or _intro_time >= _marker_time


func _player_started_moving() -> bool:
	# A board settling on sloped terrain can have speed before the first input.
	return _player.is_piloted() and _player.get_horizontal_speed() > 0.1 and (
		_player.is_forward_held() or absf(_player.get_strafe_axis()) > 0.01 or _player.is_boost_active())


func _update_retrieval(delta: float, moving: bool) -> void:
	if not _initial_pickup():
		return
	if _intro_time < 0.0:
		if not moving:
			return
		_intro_time = 0.0
	_intro_time += delta
	_refresh_mission()


func _on_tower_upgrade_chosen(index: int) -> void:
	if _director == null or not _director.is_run_active():
		return
	var level := _director.next_upgrade_tower_label.to_int()
	# The visit radius straddles the level boundary.
	if index > 0 and index <= LevelLayout.segment_count() and index in [level, level - 1]:
		_completed_tower = index
		_completion_time = 0.0


func _next_mission_tower() -> int:
	var index := _director.next_upgrade_tower_label.to_int()
	while _tower_state != null and _tower_state.has_chosen_upgrade(index) and index < LevelLayout.segment_count():
		index += 1
	return index


func _refresh_mission(delta := 0.0) -> void:
	if _director == null:
		return
	var handoff := false
	if not _director.is_run_active():
		_boss_mission = BossMission.NONE
	if _boss_mission == BossMission.ACTIVE:
		_readouts.set_mission("DEFEAT THE " + BOSS_NAME, _director.integrity, "Boss defeated 0/1")
		return
	if _boss_mission == BossMission.DEFEATED:
		if not get_tree().paused:
			_boss_completion_time += delta
		if _boss_completion_time < 1.85:
			var done := _readouts._reduced or _boss_completion_time >= Readouts.CHECK_TIMES[0]
			_readouts.set_mission("DEFEAT THE " + BOSS_NAME, _director.integrity,
				"Boss defeated %d/1" % int(done), _boss_completion_time)
			return
		_boss_mission = BossMission.NONE
		handoff = true
		_mission_target = ""
	if _completed_tower > 0:
		if _director.is_run_active() and _tower_state.has_chosen_upgrade(_completed_tower):
			if not get_tree().paused:
				_completion_time += delta
			if _completion_time < 1.85:
				_readouts.show_tower_completion(_completed_tower, _director.integrity, _completion_time)
				return
			handoff = true
			_mission_target = ""
		_completed_tower = 0
	if _initial_pickup():
		if _intro_time < 0.0:
			_readouts.set_mission("", -1)
			return
		var title := _director.get_objective_text().to_upper()
		var helper_time := _intro_time - title.length() * LETTER_TIME - LINE_PAUSE
		if helper_time < 0.0 and not _readouts._reduced:
			_readouts.set_mission(_type_line(title, int(_intro_time / LETTER_TIME), 0), -1)
		else:
			var distance := _director.get_eon_distance(_tracking_position())
			var helper := "E.O.N picked up 0/1"
			if is_finite(distance):
				helper += "   ·   " + MathUtil.format_distance_m(distance)
			if _readouts._reduced:
				_marker_time = 0.0
			elif is_inf(_marker_time):
				var count := int(helper_time / LETTER_TIME)
				if count >= helper.length():
					_marker_time = (title.length() + helper.length()) * LETTER_TIME + LINE_PAUSE + 0.24
				helper = _type_line(helper, count, title.length())
			_readouts.set_mission(title, -1, helper)
		return
	# Integrity persists across retries, but the tower only matters while carrying E.O.N.
	var integrity := -1
	if _director.has_collected_eon():
		integrity = _director.integrity
	var target := _director.get_objective_text().to_upper() if _director.is_awaiting_eon() else (
		"GET TO UPGRADE TOWER %02d" % _next_mission_tower())
	# Integrity and objective signals can arrive together. Only a new instruction restarts typing.
	if target != _mission_target:
		_mission_target = target
		_mission_elapsed = TOWER_TEXT_DELAY if handoff else 0.0
		_typed_count = 0
	_mission_elapsed += delta
	if _director.is_run_active():
		_show_tower_mission(target, integrity)
		return
	if _readouts._reduced:
		_typed_count = target.length()
	if _typed_count < target.length():
		target = _type_line(target, int(_mission_elapsed / LETTER_TIME), 0)
	_readouts.set_mission(target, integrity)


func _show_tower_mission(title: String, integrity: int) -> void:
	var elapsed := _mission_elapsed - TOWER_TEXT_DELAY
	if elapsed < 0.0:
		_readouts.set_mission("", -1)
		return
	var index := _next_mission_tower()
	var reached := _tower_state != null and _tower_state.has_visited_this_life(index)
	var chosen := _tower_state != null and _tower_state.has_chosen_upgrade(index)
	var first := "Tower %d reached %d/1" % [index, int(reached)]
	var second := "Upgrade chosen %d/1" % int(chosen)
	if _readouts._reduced:
		_typed_count = title.length() + first.length() + second.length()
		_readouts.set_mission(title, integrity, first + "\n" + second)
		return
	var shown := _type_line(title, int(elapsed / LETTER_TIME), 0)
	elapsed -= title.length() * LETTER_TIME + LINE_PAUSE
	var helper := ""
	if elapsed >= 0.0:
		helper = _type_line(first, int(elapsed / LETTER_TIME), title.length())
		elapsed -= first.length() * LETTER_TIME + LINE_PAUSE
		if elapsed >= 0.0:
			helper += "\n" + _type_line(second, int(elapsed / LETTER_TIME), title.length() + first.length())
	_readouts.set_mission(shown, integrity if not helper.is_empty() else -1, helper)


func _update_eon_tracker() -> void:
	if _eon_tracker == null or _eon_tracker_label == null or _director == null:
		return
	var track_pos := _tracking_position()
	var should_show_tracker := _tracker_ready() and _director.should_show_eon_tracker(track_pos)
	var camera := get_viewport().get_camera_3d()
	_tower_pointer.visible = false
	if camera != null and _director.is_run_active() and not _player.is_run_ended():
		var tower := _find_next_objective_tower()
		if tower != null:
			var distance := MathUtil.horizontal_distance(track_pos, tower.global_position)
			if distance >= TOWER_ARRIVAL_M:
				_place_tower_pointer(camera, tower)
	var rescue := should_show_tracker and camera != null
	_eon_tracker.modulate.a = _compass_bar.tracker_signal if rescue and _compass_bar != null else 1.0
	if rescue != _rescue_marker_active:
		_rescue_marker_active = rescue
		if rescue:
			_range_ping.play()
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


func _draw_tower_marker() -> void:
	CompassBar.draw_marker(_tower_pointer, Vector2.ZERO, CompassBar.TOWER_COLOR, 1.8, _tower_arrow)


func _place_tower_pointer(camera: Camera3D, tower: UpgradeTower) -> void:
	var mesh := tower.get_node_or_null("OutpostVisual/Structure") as MeshInstance3D
	var roof := tower.global_position
	if mesh != null:
		roof = mesh.to_global(Vector3.UP * mesh.get_aabb().end.y)
	var screen := get_viewport().get_visible_rect().size
	var margin := Vector2(24, 80)
	var direction := Vector2.ZERO
	if camera.is_position_behind(roof):
		direction = Vector2.LEFT if camera.to_local(roof).x < 0.0 else Vector2.RIGHT
		_tower_pointer.position = screen * 0.5 + direction * (screen.x * 0.5 - margin.x)
	else:
		var point := camera.unproject_position(roof) + Vector2.UP * 14.0
		_tower_pointer.position = point.clamp(margin, screen - margin)
		if point != _tower_pointer.position:
			direction = (point - _tower_pointer.position).normalized()
	if direction != _tower_arrow:
		_tower_arrow = direction
		_tower_pointer.queue_redraw()
	_tower_pointer.visible = true
	if _announced_tower != tower.tower_index:
		_announced_tower = tower.tower_index
		_tower_chime.play()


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
	CompassBar.draw_marker(panel, center, CompassBar.EON_COLOR, 2.6 * _rescue_scale, _rescue_arrow)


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
		_death_buttons.visible = not _abandon_prompt.visible
	if _try_again_button != null:
		_try_again_button.visible = true
		_try_again_button.disabled = not can_retry
		if can_retry and _director != null:
			var pct := int(round(_director.next_try_again_bonus() * 100.0))
			if pct > 0:
				_try_again_button.text = "Continue (+%d%% difficulty)" % pct
			else:
				_try_again_button.text = "Continue"
		else:
			_try_again_button.text = "Continue"
		if not can_retry:
			_continue_tip.hide()
		_try_again_button.modulate = (
			Color(1, 1, 1, 1) if can_retry else Color(0.55, 0.55, 0.55, 0.85)
		)
	if _restart_button != null:
		_restart_button.text = "New game"
		_restart_button.disabled = false
		_restart_button.tooltip_text = (
			"Abandon the E.O.N and forsake your duty" if can_retry
			else "You have failed. Try again."
		)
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


func _build_continue_tip() -> void:
	_continue_tip.name = "ContinueTip"
	_continue_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_continue_tip.z_index = 20
	_continue_tip.add_theme_stylebox_override("panel", MenuUI.tooltip_box())
	_try_again_button.add_child(_continue_tip)
	var message := MenuUI.label(_continue_tip, "Your journey is not over.\nI am alive. Pick me up.", 30, Color(0.97, 0.92, 0.78))
	message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_continue_tip.hide()
	_try_again_button.mouse_entered.connect(_show_continue_tip)
	_try_again_button.mouse_exited.connect(_continue_tip.hide)
	_try_again_button.hidden.connect(_continue_tip.hide)
	_try_again_button.resized.connect(_position_continue_tip)


func _show_continue_tip() -> void:
	if not _try_again_button.disabled:
		_continue_tip.show()
		_position_continue_tip()


func _position_continue_tip() -> void:
	var size := _continue_tip.get_combined_minimum_size()
	_continue_tip.size = size
	_continue_tip.position = Vector2((_try_again_button.size.x - size.x) * 0.5, -size.y - 12.0)


func _build_abandon_prompt() -> void:
	_abandon_prompt = ColorRect.new()
	_abandon_prompt.color = Color(0.01, 0.025, 0.06, 0.8)
	_abandon_prompt.hide()
	_stopped_overlay.add_child(_abandon_prompt)
	var center := CenterContainer.new()
	_abandon_prompt.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stack := MenuUI.stack(MenuUI.panel(center, Vector2(540, 0)), 24)
	_abandon_message = MenuUI.label(stack, "", 32, MenuUI.GOLD)
	_abandon_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var buttons := MenuUI.row(stack)
	_abandon_back = MenuUI.button(buttons, "Back", _cancel_abandon, true)
	var abandon := MenuUI.button(buttons, "Abandon", _restart_run)
	for button in [_abandon_back, abandon]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_menu_audio.watch(button)


func _input(event: InputEvent) -> void:
	if _abandon_prompt != null and _abandon_prompt.is_visible_in_tree() and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_cancel_abandon()


func _cancel_abandon() -> void:
	_menu_audio.play(&"back")
	_abandon_prompt.hide()
	_death_buttons.show()
	_restart_button.grab_focus()


func _on_restart_pressed() -> void:
	if _director != null and _director.remaining_integrity() > 9.0:
		_abandon_message.text = "E.O.N. still has %s integrity.\nAbandon your duty?" % _director.integrity_text()
		_death_buttons.hide()
		_abandon_prompt.show()
		_abandon_back.grab_focus()
		return
	_restart_run()


func _restart_run() -> void:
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
	if director.has_signal("boss_defeated") and not director.boss_defeated.is_connected(_on_boss_defeated):
		director.boss_defeated.connect(_on_boss_defeated)
	if director.has_signal("boss_spawned") and not director.boss_spawned.is_connected(_on_boss_spawned):
		director.boss_spawned.connect(_on_boss_spawned)
	if director.has_signal("boss_health_changed") and not director.boss_health_changed.is_connected(_on_boss_health_changed):
		director.boss_health_changed.connect(_on_boss_health_changed)
	if director.has_signal("boss_despawned") and not director.boss_despawned.is_connected(_on_boss_despawned):
		director.boss_despawned.connect(_on_boss_despawned)
	if director.has_method("living_boss"):
		var living: Variant = director.call("living_boss")
		if living != null and living is SwarmPill:
			_on_boss_spawned(living)


func _on_boss_spawned(boss: Node) -> void:
	if boss != null and boss.has_method("get_health") and boss.has_method("get_max_health"):
		_boss_mission = BossMission.ACTIVE
		_refresh_mission()
		_show_boss_health_bar(int(boss.call("get_health")), int(boss.call("get_max_health")))


func _on_boss_health_changed(current: int, max_hp: int) -> void:
	_show_boss_health_bar(current, max_hp)


func _on_boss_defeated() -> void:
	_boss_mission = BossMission.DEFEATED
	_boss_completion_time = 0.0


func _on_boss_despawned() -> void:
	_hide_boss_health_bar()
	if _boss_mission == BossMission.ACTIVE:
		_boss_mission = BossMission.NONE
		_refresh_mission()


func _show_boss_health_bar(current: int, max_hp: int) -> void:
	if _boss_health_panel == null or _boss_health_bar == null:
		return
	var cap := maxi(max_hp, 1)
	_boss_health_bar.max_value = float(cap)
	_boss_health_bar.value = float(clampi(current, 0, cap))
	if _boss_health_label != null:
		_boss_health_label.text = "%s  %d / %d" % [BOSS_NAME, maxi(current, 0), cap]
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


func _bonus_scan_allowed() -> bool:
	return _director == null or _director.has_collected_eon()


func _arm_bonus_radar_for_level(level: int) -> void:
	_bonus_radar_pending_level = 0
	_bonus_radar_delay = 0.0
	if not _bonus_scan_allowed():
		return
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
	if not _bonus_scan_allowed():
		return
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


func _update_compass(delta: float) -> void:
	if _compass_bar == null:
		return
	_ensure_camera()
	if _camera == null:
		return

	var yaw := _camera.get_follow_yaw()
	_compass_bar.set_yaw(yaw)

	var track_pos := _tracking_position()
	var storm = GliderPlayer.Sandstorm.at(_player)
	var noise: float = storm.interference(track_pos) if storm != null else 0.0
	var inside: float = storm.rider_exposure(track_pos) if storm != null else 0.0
	_compass_bar.update_signal(delta, noise, inside, GameSettings.preferences.get("reduced", false))
	_compass_bar.set_poi_bearing(NAN)
	_compass_bar.set_outpost_bearings(_resolve_outpost_bearings(track_pos))

	if _director != null and _tracker_ready() and _director.should_show_eon_tracker(track_pos):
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
	if dist < TOWER_ARRIVAL_M:
		return []
	return [MathUtil.bearing_to(track_pos, tower.global_position)]


func _find_next_objective_tower() -> UpgradeTower:
	if _director == null:
		return null
	var tower_n := _next_mission_tower()
	var offsets: Array[float] = LevelLayout.tower_x_offsets_from_origin()
	if tower_n < 1 or tower_n > offsets.size():
		return null
	var origin_x := _run_origin_x()
	var target_x := origin_x + offsets[tower_n - 1]
	var best: UpgradeTower = null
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


func _update_aim_chip(delta: float) -> void:
	var aiming := _rig != null and _rig.is_weapon_aiming()
	if _aim_panel != null and aiming != _aim_active:
		_apply_aim_border(aiming)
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
		if aiming:
			_track_aim_previews()
		_collect_fired_targets(true, aiming)
	if _aim_reticle_pool.is_empty():
		_aim_reticle_layer.visible = active
		return
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	var pixels := _aim_reticle_layer.get_viewport_transform().get_scale()
	var locked := false
	for marker in _aim_reticle_pool:
		if marker.target_id == 0:
			continue
		if not playing:
			marker.release()
		else:
			if not enabled:
				marker.tracked = false
			marker.advance(_camera, delta, aiming, reduced, pixels)
			if _manual_aim_sec >= AimBracket.LOCK_SEC and not locked:
				locked = marker.has_visible_lock()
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
func watch_primary_shot(target: Node3D, source: Node = null) -> void:
	if target.get_viewport() == get_viewport():
		_bracket_for(target, _aim_active).track_weapon(_weapon_bit(source))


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


func _weapon_bit(source: Node) -> int:
	if source is RifleBullet:
		return 1
	if source is LaserBeam:
		return 2
	if source is AutoTesla:
		return 4
	if source is RocketMissile or source is AutoRocket:
		return 8
	if source is AutoShotgun:
		return 16
	return 0


func _collect_fired_targets(track: bool = false, aiming: bool = false) -> Array[Node3D]:
	var targets: Array[Node3D] = []
	var shots: Array[Node3D] = []
	for source in get_tree().get_nodes_in_group(WeaponTargeting.RETICLE_SOURCES):
		if source.is_queued_for_deletion() or source.get_viewport() != get_viewport():
			continue
		shots.clear()
		source.call("append_reticle_targets", shots)
		for target in shots:
			if not is_instance_valid(target) or target.is_queued_for_deletion():
				continue
			if target is SwarmPill and not target.is_alive():
				continue
			if track:
				_bracket_for(target, aiming).track_weapon(_weapon_bit(source))
			elif not targets.has(target):
				targets.append(target)
	return targets


func _track_aim_previews() -> void:
	if _rig == null:
		return
	const PATHS := ["AutoRifle", "AutoLaser", "AutoTesla", "AutoRocket", "AutoShotgun"]
	for index in PATHS.size():
		var weapon := _rig.get_node_or_null(PATHS[index])
		if weapon == null or not weapon.has_method("preview_lock"):
			continue
		# Rocket previews come from the launcher as each lock is acquired.
		if weapon is AutoRocket:
			continue
		if weapon.has_method("preview_volley") and weapon.get_projectile_count() > 1:
			for enemy in weapon.preview_volley():
				_bracket_for(enemy, true).track_weapon(1 << index)
			continue
		var lock := weapon.call("preview_lock") as Node3D
		if lock == null or not is_instance_valid(lock):
			continue
		_bracket_for(lock, true).track_weapon(1 << index)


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


func _make_aim_panel_style() -> StyleBoxFlat:
	var panel := StyleBoxFlat.new()
	panel.content_margin_left = 12.0
	panel.content_margin_top = 10.0
	panel.content_margin_right = 12.0
	panel.content_margin_bottom = 10.0
	panel.bg_color = Color("09142798")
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
	var world_pos := _player.global_position + Vector3(0.0, _camera.look_height, 0.0)
	if _camera.is_position_behind(world_pos):
		return {"screen_pos": fallback, "valid": false}
	return {"screen_pos": _camera.unproject_position(world_pos), "valid": true}
