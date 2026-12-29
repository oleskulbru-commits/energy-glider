extends Control

## The gauges track the rider horizontally and stay low in the frame.
## Only the transform changes while steering. The arcs share a shader, and
## the instrument lettering is redrawn only when its displayed values change.
const ARC := preload("res://shaders/flight_gauge.gdshader")
const Style := preload("res://scripts/ui/flight_hud_style.gd")
const WHITE := Color("fff9e9")
const MINT := Color("8affd3")
const FULL_HP := Color("b1edc7")
const ICE := Color("88ebff")
const BOOST_ORANGE := Color("ffa34d")
const CHARGING_GREEN := Color("78ff9e")
const FULL_BLUE := Color("65caff")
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
var _hp := 0
var _hp_ratio := 1.0
var _speed := -1
var _wind_value := 0
var _wind_slide := 0.0
var _air_alpha := 0.0
var _diving := false
var _adjusting := false
var _charge := -1
var _mode := ""
var _energy_color := ICE
var _charge_color := FULL_BLUE
var _solar_phase := -1.0
var _cooling_progress := -1.0
var _anchor_x := NAN
var _steer := 0.0
var _hit := 0.0
var _strength := 0.0
var _heal := 0.0
const REGEN_SEC := 0.78
var _regen_gains: Array[Vector2] = [] # Actual HP gained and age in seconds.
var _reduced := false
var _hud_scale := 1.0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	modulate.a = 0.84
	_left = _gauge(true)
	_right = _gauge(false)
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
	health.regenerated.connect(_regenerated)
	_health_changed(health.get_current(), health.get_max())


func preferences(factor: float, reduced: bool) -> void:
	_hud_scale = factor
	_reduced = reduced
	if reduced:
		reset_motion()


func reset_motion() -> void:
	_regen_gains.clear()
	queue_redraw()
	_anchor_x = NAN
	_hit = 0.0
	_heal = 0.0
	_steer = 0.0
	_solar_phase = -1.0
	_cooling_progress = -1.0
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


func _regenerated(amount: int) -> void:
	_regen_gains.append(Vector2(amount, 0.0))
	queue_redraw()


func _feedback(delta: float) -> void:
	if not _regen_gains.is_empty():
		for i in range(_regen_gains.size() - 1, -1, -1):
			_regen_gains[i].y += delta
			if _regen_gains[i].y >= REGEN_SEC:
				_regen_gains.remove_at(i)
		queue_redraw()
	if _heal > 0.0:
		_heal = maxf(0.0, _heal - delta / HEAL_SEC)
		_left.set_shader_parameter(&"heal", _heal * (0.35 if _reduced else 1.0))
	if _hit > 0.0:
		_hit = maxf(0.0, _hit - delta / HIT_SEC)
		var pulse := _hit * _strength
		_left.set_shader_parameter(&"hit", pulse)
		_right.set_shader_parameter(&"hit", pulse * 0.8)


func update_flight(board: GliderPlayer, camera: Camera3D, delta: float, solar: bool) -> void:
	var point := board.global_position + Vector3.UP * 1.05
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
	_read_drive(board, solar)
	_update_hints(board, delta)
	_update_energy_effects(board, solar, delta)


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


func _update_hints(board: GliderPlayer, delta: float) -> void:
	var air := smoothstep(1.0, 1.28, board.get_airtime())
	var diving := board.is_diving()
	var adjusting := not diving and board.is_manually_tilting()
	var bonus := board.get_wind_speed_change()
	var wind := _wind_value
	var active := not is_zero_approx(bonus)
	if active:
		wind = (-1 if bonus < 0.0 else 1) * maxi(1, roundi(absf(bonus)))
	var slide := move_toward(_wind_slide, 1.0 if active else 0.0, delta / 0.32)
	if air == _air_alpha and diving == _diving and adjusting == _adjusting and wind == _wind_value and slide == _wind_slide:
		return
	_air_alpha = air
	_diving = diving
	_adjusting = adjusting
	_wind_value = wind
	_wind_slide = slide
	queue_redraw()


func _read_drive(board: GliderPlayer, solar: bool) -> void:
	var speed := roundi(board.get_travel_speed())
	var charge := roundi(board.get_charge_ratio() * 100.0)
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
	if mode != "COOLING" and charge < 20:
		color = AMBER if charge > 0 else CORAL
	var percent_color := WHITE
	if mode == "COOLING" or charge <= 0:
		percent_color = CRITICAL_RED
	elif mode == "BOOST":
		percent_color = BOOST_ORANGE
	elif charge >= 100:
		percent_color = FULL_BLUE
	elif solar or (board.get_battery_ratio() > 0.0 and not board._is_daytime()):
		percent_color = CHARGING_GREEN
	if _speed == speed and _charge == charge and _mode == mode and _energy_color == color and _charge_color == percent_color:
		return
	_charge_color = percent_color
	_speed = speed
	_charge = charge
	_mode = mode
	_energy_color = color
	_right.set_shader_parameter(&"fill", charge * 0.01)
	_right.set_shader_parameter(&"tint", color)
	queue_redraw()


func _text(value: String, x: float, baseline: float, px: int, tint: Color) -> void:
	Style.instrument(self, Vector2(x, baseline), value, px, tint)


func _key_hint(x: float, width: float, key: String, action: String, tint: Color) -> void:
	var box := StyleBoxFlat.new()
	box.set_corner_radius_all(9)
	box.set_border_width_all(3)
	box.border_color = Color(tint, _air_alpha)
	box.bg_color = Color(0.03, 0.07, 0.12, 0.55 * _air_alpha)
	if tint == MINT and not _reduced:
		box.shadow_color = Color(tint, _air_alpha * 0.4)
		box.shadow_size = 10
	draw_style_box(box, Rect2(x, -21, width, 42))
	var key_width := Style.FONT.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
	_text(key, x + (width - key_width) * 0.5, 10, 28, box.border_color)
	_text(action, x + width + 16, 10, 28, box.border_color)


func _draw() -> void:
	if _air_alpha > 0.0:
		draw_set_transform(Vector2(0, 170.0 / _hud_scale))
		_key_hint(-190, 54, "F", "DIVE", MINT if _diving else ICE)
		_key_hint(-12, 84, "LMB", "ADJUST", MINT if _adjusting else (Color("9ca9b2") if _diving else ICE))
	var critical := PlayerHealth.is_critical(_hp_ratio)
	var life := CRITICAL_RED if critical else MINT
	draw_set_transform(Vector2(-172 - GAP, 0), 0.085)
	var hp_size := 48 if _hp >= 100 else 56
	var width := Style.FONT.get_string_size(str(_hp), HORIZONTAL_ALIGNMENT_LEFT, -1, hp_size).x
	_text(str(_hp), -width * 0.5, 4, hp_size, FULL_HP if _hp_ratio == 1.0 else WHITE)
	draw_rect(Rect2(-25, 25, 17, 3), life)
	draw_rect(Rect2(-18, 18, 3, 17), life)
	_text("HP", -3, 34, 22, life)
	for gain in _regen_gains:
		var t := gain.y / REGEN_SEC
		var alpha := smoothstep(0.0, 0.09, t) * (1.0 - smoothstep(0.48, 1.0, t))
		var y := -56.0 if _reduced else -56.0 - 96.0 * t
		var x := -20.0
		var value := "+%d" % int(gain.x)
		_text(value, x + 2, y + 2, 36, Color(0.02, 0.12, 0.08, alpha))
		_text(value, x, y, 36, Color("62ff99", alpha))
	if critical:
		_text("CRITICAL", -40, 80, 22, WHITE)

	draw_set_transform(Vector2(178 + GAP, 0), -0.085)
	var speed_size := 60 if _speed < 100 else 45
	var speed_width := Style.FONT.get_string_size(str(_speed), HORIZONTAL_ALIGNMENT_LEFT, -1, speed_size).x
	# Keep the unit stationary when the speed changes digit count.
	_text(str(_speed), 22 - speed_width, 6, speed_size, WHITE)
	_text("m/s", 27, 3, 22, WHITE)
	if _wind_slide > 0.0:
		var fade := smoothstep(0.0, 1.0, _wind_slide)
		var x := 94.0 if _reduced else lerpf(72.0, 94.0, fade)
		var tint := MINT if _wind_value > 0 else CRITICAL_RED
		_text("%+d m/s" % _wind_value, x, 2, 34, Color(tint, fade))
	draw_colored_polygon(PackedVector2Array([
		Vector2(-19, 16), Vector2(-14, 16), Vector2(-18, 25), Vector2(-15, 25),
		Vector2(-24, 39), Vector2(-21, 30), Vector2(-25, 30)
	]), _energy_color)
	var percent := "%d%%" % _charge
	_text(percent, -1, 40, 30, Color("071121ad"))
	_text(percent, -3, 38, 30, _charge_color)
	if not _mode.is_empty():
		var mode_width := Style.FONT.get_string_size(_mode, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		_text(_mode, -mode_width * 0.5, 80, 22, _energy_color)
