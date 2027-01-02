extends Control

## The gauges track the rider horizontally and stay low in the frame.
## Only the transform changes while steering. The arcs share a shader, and
## the instrument lettering is redrawn only when its displayed values change.
enum ChargeTarget { NONE, BOOST, BATTERY }

const ARC := preload("res://shaders/flight_gauge.gdshader")
const Style := preload("res://scripts/ui/flight_hud_style.gd")
const WHITE := Color("fff9e9")
const MINT := Color("8affd3")
const ICE := Color("88ebff")
const AMBER := Color("ffdb91")
const CORAL := Color("ff8969")
const CRITICAL_RED := Color("ff5658")
const HEIGHT_RATIO := 0.705
const GAUGE_SCALE := 0.63
# Horizontal clearance on each side of the rider, in gauge-local units.
const GAP := 115.0
const SWAY := 6.0
const HIT_SEC := 0.20
const HEAL_SEC := 0.32
const SOLAR_SWEEP_SEC := 2.35

var _left: ShaderMaterial
var _right: ShaderMaterial
@onready var _charge_icon := Style.charging_battery(AMBER)
var _hp := 0
var _hp_ratio := 1.0
var _speed := -1
var _charge := -1
var _mode := ""
var _energy_color := ICE
var _solar_phase := -1.0
var _cooling_progress := -1.0
var _anchor_x := NAN
var _steer := 0.0
var _hit := 0.0
var _strength := 0.0
var _heal := 0.0
var _reduced := false
var _hud_scale := 1.0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	modulate.a = 0.84
	_left = _gauge(true)
	_right = _gauge(false)
	add_child(_charge_icon)
	reset_motion()
	hide()


func _gauge(left: bool) -> ShaderMaterial:
	var quad := ColorRect.new()
	quad.name = "Health" if left else "Thruster"
	quad.position = Vector2(-280 - GAP if left else 72 + GAP, -104)
	quad.size = Vector2(208, 208)
	quad.mouse_filter = MOUSE_FILTER_IGNORE
	quad.show_behind_parent = true
	var shader := ShaderMaterial.new()
	shader.shader = ARC
	shader.set_shader_parameter(&"left_side", left)
	quad.material = shader
	add_child(quad)
	return shader


func bind_health(health: PlayerHealth) -> void:
	health.health_changed.connect(_health_changed)
	health.damaged.connect(_damaged)
	health.healed.connect(_healed)
	_health_changed(health.get_current(), health.get_max())


func preferences(factor: float, reduced: bool) -> void:
	_hud_scale = factor
	_reduced = reduced
	if reduced:
		reset_motion()


func reset_motion() -> void:
	_anchor_x = NAN
	_hit = 0.0
	_heal = 0.0
	_steer = 0.0
	_solar_phase = -1.0
	_cooling_progress = -1.0
	_charge_icon.self_modulate.a = 1.0
	_right.set_shader_parameter(&"solar_head", -1.0)
	_right.set_shader_parameter(&"cooling", -1.0)
	_left.set_shader_parameter(&"hit", 0.0)
	_right.set_shader_parameter(&"hit", 0.0)
	_left.set_shader_parameter(&"heal", 0.0)


func _health_changed(current: int, maximum: int) -> void:
	_hp = current
	_hp_ratio = clampf(float(current) / maxi(maximum, 1), 0.0, 1.0)
	_left.set_shader_parameter(&"fill", _hp_ratio)
	_left.set_shader_parameter(&"tint", CRITICAL_RED if PlayerHealth.is_critical(_hp_ratio) else MINT)
	queue_redraw()


func _damaged(amount: int) -> void:
	if _reduced or amount <= 0:
		return
	# Repeated burn ticks and simultaneous hits share a single short envelope.
	_strength = maxf(_strength * _hit, 0.6 if amount < 10 else 1.0)
	_hit = 1.0


func _healed(_amount: int) -> void:
	_heal = 1.0


func _feedback(delta: float) -> void:
	if _heal > 0.0:
		_heal = maxf(0.0, _heal - delta / HEAL_SEC)
		_left.set_shader_parameter(&"heal", _heal * (0.35 if _reduced else 1.0))
	if _hit > 0.0:
		_hit = maxf(0.0, _hit - delta / HIT_SEC)
		var pulse := _hit * _strength
		_left.set_shader_parameter(&"hit", pulse)
		_right.set_shader_parameter(&"hit", pulse * 0.8)


func update_flight(board: GliderPlayer, camera: Camera3D, delta: float, target: ChargeTarget,
		charge_icon_alpha: float) -> void:
	var point := board.get_global_transform_interpolated().origin + Vector3.UP * 1.05
	visible = not board.is_run_ended() and camera != null and not camera.is_position_behind(point)
	if not visible:
		_anchor_x = NAN
		return
	var screen := get_viewport_rect().size
	var unit := minf(screen.x / 1280.0, screen.y / 720.0)
	var zoom := unit * GAUGE_SCALE * _hud_scale
	# Ignore projected height, even during jumps, camera shake and combat.
	var rider_x := camera.unproject_position(point).x
	if is_nan(_anchor_x) or absf(rider_x - _anchor_x) > screen.x * 0.25:
		_anchor_x = rider_x
	else:
		_anchor_x = lerpf(_anchor_x, rider_x, 1.0 - exp(-8.0 * delta))
	_steer = 0.0 if _reduced else lerpf(_steer, board.get_steer_axis(), 1.0 - exp(-6.0 * delta))
	var margin := (282.0 + GAP) * zoom
	var x := clampf(_anchor_x + SWAY * _steer * unit, margin, screen.x - margin)
	position = Vector2(x, screen.y * HEIGHT_RATIO)
	scale = Vector2.ONE * zoom
	_feedback(delta)
	_read_drive(board, target == ChargeTarget.BATTERY)
	if _charge_icon.visible and not _reduced:
		_charge_icon.self_modulate.a = charge_icon_alpha
	_update_energy_effects(board, target == ChargeTarget.BOOST, delta)


func _update_energy_effects(board: GliderPlayer, solar: bool, delta: float) -> void:
	# Recovery and charge can advance at different rates, especially after dark.
	# The inner track measures cooldown. Keep the segments and % on real charge.
	var recovery := 1.0 - board.get_overheat_cooldown_ratio() if board.is_overheated() else -1.0
	if recovery != _cooling_progress:
		_cooling_progress = recovery
		_right.set_shader_parameter(&"cooling", recovery)

	# Leave a short pause between glints. Advancing from delta freezes the
	# sweep along with the game, without redrawing the instrument text.
	if solar and recovery < 0.0:
		_solar_phase = fmod(maxf(_solar_phase, 0.0) + delta / SOLAR_SWEEP_SEC, 1.0)
		var head := board.get_charge_ratio() if _reduced else lerpf(-0.12, 1.42, _solar_phase)
		_right.set_shader_parameter(&"solar_head", head)
	elif _solar_phase >= 0.0:
		_solar_phase = -1.0
		_right.set_shader_parameter(&"solar_head", -1.0)


func _read_drive(board: GliderPlayer, charging_battery: bool) -> void:
	var speed := roundi(board.get_horizontal_speed())
	var charge := Style.energy_percent(board.get_charge_ratio())
	var mode := ""
	var color := ICE
	if board.is_overheated():
		mode = "COOLING"
		color = CORAL
	elif board.is_braking():
		mode = "BRAKE"
	elif board.is_boost_active():
		mode = "BOOST"
	elif charge <= 0:
		mode = "EMPTY"
	elif charging_battery:
		mode = "CHARGING"
	if mode != "COOLING" and charge < 20:
		color = AMBER if charge > 0 else CORAL
	if _speed == speed and _charge == charge and _mode == mode and _energy_color == color:
		return
	_speed = speed
	_charge = charge
	_mode = mode
	_charge_icon.visible = mode == "CHARGING"
	_energy_color = color
	_right.set_shader_parameter(&"fill", charge * 0.01)
	_right.set_shader_parameter(&"tint", color)
	queue_redraw()


func _text(value: String, x: float, baseline: float, px: int, tint: Color) -> void:
	Style.instrument(self, Vector2(x, baseline), value, px, tint)


func _draw() -> void:
	var critical := PlayerHealth.is_critical(_hp_ratio)
	var life := CRITICAL_RED if critical else MINT
	draw_set_transform(Vector2(-172 - GAP, 0), 0.085)
	var hp_size := 48 if _hp >= 100 else 56
	var width := Style.FONT.get_string_size(str(_hp), HORIZONTAL_ALIGNMENT_LEFT, -1, hp_size).x
	_text(str(_hp), -width * 0.5, 4, hp_size, WHITE)
	draw_rect(Rect2(-25, 25, 17, 3), life)
	draw_rect(Rect2(-18, 18, 3, 17), life)
	_text("HP", -3, 34, 22, life)
	if critical:
		_text("CRITICAL", -40, 80, 22, WHITE)

	var drive := Transform2D(-0.085, Vector2(178 + GAP, 0))
	draw_set_transform_matrix(drive)
	var speed_size := 60 if _speed < 100 else 45
	var speed_width := Style.FONT.get_string_size(str(_speed), HORIZONTAL_ALIGNMENT_LEFT, -1, speed_size).x
	# Keep the unit stationary when the speed changes digit count.
	_text(str(_speed), 22 - speed_width, 6, speed_size, WHITE)
	_text("m/s", 27, 3, 22, WHITE)
	draw_colored_polygon(PackedVector2Array([
		Vector2(-19, 16), Vector2(-14, 16), Vector2(-18, 25), Vector2(-15, 25),
		Vector2(-24, 39), Vector2(-21, 30), Vector2(-25, 30)
	]), _energy_color)
	_text("%d%%" % _charge, -3, 35, 22, _energy_color)
	if not _mode.is_empty():
		var x := -0.5 * Style.FONT.get_string_size(_mode, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		var tint := _energy_color
		if _mode == "CHARGING":
			# Centre the icon and label together. Keep the full boost arc cyan.
			x += 16.0
			tint = AMBER
			_charge_icon.transform = drive.translated_local(Vector2(x - 20, 72))
			_text(_mode, x, 82, 22, Color("091426b0"))
		_text(_mode, x, 80, 22, tint)
