extends Control

## Fixed flight information. Only changes to the displayed values redraw it.
const Style := preload("res://scripts/ui/flight_hud_style.gd")
const WHITE := Color("fff9e9")
const GOLD := Color("ffdb91")
const ICE := Color("88ebff")
const LOW := Color("ff8969")
const CHARGE_PULSE_SEC := 2.2
const WeaponReadout := preload("res://scripts/ui/weapon_readout.gd")
const INSET := Vector2(38, 50)

var _edge := GradientTexture2D.new()
var _title := ""
var _helper := ""
var _completion_age := -1.0
const CHECK_TIMES := [0.14, 0.48]
var _integrity := -1
const LOSS_DURATION := 1.15
var _loss_points := 0
var _loss_age := 0.0
var _battery := -1
var _solar := false
var _battery_fill := Node2D.new()
var _charge_material := ShaderMaterial.new()
var _charge_phase := 0.0
var _reduced := false
var _weapons: Array[WeaponReadout] = []
var _factor := 1.0


func _ready() -> void:
	set_process(false)
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_edge.width = 2
	_edge.height = 128
	_edge.fill_to = Vector2.DOWN
	_edge.gradient = Gradient.new()
	_edge.gradient.colors = PackedColorArray([Color("0711216d"), Color("07112100")])
	# Pulse only the filled segments without redrawing the fixed instruments.
	_charge_material.shader = preload("res://shaders/battery_charge.gdshader")
	_battery_fill.material = _charge_material
	_battery_fill.draw.connect(_draw_battery_fill)
	add_child(_battery_fill)
	resized.connect(queue_redraw)


func preferences(factor: float, reduced: bool) -> void:
	_factor = factor
	_reduced = reduced
	if reduced:
		_reset_charge_pulse()
	queue_redraw()


func show_integrity_loss(points: int) -> void:
	_loss_points = points
	_loss_age = 0.0
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	_loss_age += delta
	if _loss_age >= LOSS_DURATION:
		_loss_points = 0
		set_process(false)
	queue_redraw()


func show_tower_completion(index: int, integrity: int, age: float) -> void:
	var reached := _reduced or age >= CHECK_TIMES[0]
	var chosen := _reduced or age >= CHECK_TIMES[1]
	set_mission("GET TO UPGRADE TOWER %02d" % index, integrity,
		"Tower %d reached %d/1\nUpgrade chosen %d/1" % [index, int(reached), int(chosen)], age)


func set_mission(title: String, integrity: int, helper := "", completion_age := -1.0) -> void:
	if _completion_age != completion_age:
		_completion_age = completion_age
		queue_redraw()
	if integrity < 0 and _loss_points > 0:
		_loss_points = 0
		set_process(false)
	if _title != title or _integrity != integrity or _helper != helper:
		_helper = helper
		_title = title
		_integrity = integrity
		queue_redraw()


func set_battery(ratio: float, solar: bool, delta: float) -> void:
	var value := roundi(ratio * 100.0)
	if _battery != value or _solar != solar:
		_battery = value
		_solar = solar
		if not solar:
			_reset_charge_pulse()
		_battery_fill.queue_redraw()
		queue_redraw()
	if solar and not _reduced:
		_charge_phase = fmod(_charge_phase + delta / CHARGE_PULSE_SEC, 1.0)
		_charge_material.set_shader_parameter(&"pulse_phase", _charge_phase)


func _reset_charge_pulse() -> void:
	_charge_phase = 0.0
	_charge_material.set_shader_parameter(&"pulse_phase", -1.0)


func set_loadout(state: RunUpgradeState) -> void:
	_weapons.clear()
	for id in state.owned_weapon_ids():
		var family := StringName(id)
		_weapons.append(WeaponReadout.new(family, maxi(state.weapon_level(family), 1)))
	queue_redraw()


func _draw() -> void:
	var unit := minf(size.x / 1280.0, size.y / 720.0)
	var scale_xy := Vector2.ONE * unit * _factor
	draw_texture_rect(_edge, Rect2(0, 0, size.x, 143.0 * scale_xy.y), false)
	draw_set_transform(size, PI)
	draw_texture_rect(_edge, Rect2(0, 0, size.x, 130.0 * scale_xy.y), false)

	var inset := INSET * unit
	var exit_ratio := 0.0 if _reduced else smoothstep(1.53, 1.85, _completion_age)
	var origin := inset - Vector2.RIGHT * 540.0 * scale_xy.x * exit_ratio
	draw_set_transform(origin, 0.0, scale_xy)
	if not _title.is_empty():
		var tower := PackedVector2Array([Vector2(0,14), Vector2(13,-13), Vector2(18,-13),
			Vector2(31,14), Vector2(27,14), Vector2(21,3), Vector2(10,3), Vector2(4,14)])
		draw_colored_polygon(tower, Color(GOLD, 0.23))
		tower.append(tower[0])
		draw_polyline(tower, GOLD, 1.15, true)
		draw_line(Vector2(0, 17), Vector2(32, 17), GOLD, 1.2)
		# Keep the tower number clear of the compass at large HUD text sizes.
		var title := _title
		if _factor > 1.1 and title.begins_with("GET TO "):
			Style.instrument(self, Vector2(44, -14), "GET TO", 20, WHITE)
			title = title.trim_prefix("GET TO ")
		Style.instrument(self, Vector2(44, 9), title, 26, WHITE)
		if not _helper.is_empty():
			var lines := _helper.split("\n")
			for i in lines.size():
				var at := Vector2(44, 35 + 20 * i)
				var color := Color.WHITE
				if _completion_age >= 0.0:
					var age: float = _completion_age - CHECK_TIMES[i]
					if age >= 0.0 or _reduced:
						color = GOLD
						var pulse := 0.0 if _reduced else sin(PI * clampf(age / 0.32, 0.0, 1.0))
						draw_set_transform(origin + at * scale_xy, 0.0, scale_xy * (1.0 + pulse * 0.09))
						at = Vector2.ZERO
						draw_polyline(PackedVector2Array([Vector2(-20,-6), Vector2(-16,-2),
							Vector2(-8,-11)]), GOLD, 2.0, true)
				Style.instrument(self, at, lines[i], 16, color)
				draw_set_transform(origin, 0.0, scale_xy)
	draw_set_transform(inset, 0.0, scale_xy)
	if _integrity >= 0:
		var y := 84 if _title.begins_with("GET TO ") or not _helper.is_empty() else 46
		Style.instrument(self, Vector2(0, y), "E.O.N.", 20, ICE)
		draw_rect(Rect2(62, y - 9, 100, 3), Color(ICE, 0.28))
		draw_rect(Rect2(62, y - 9, _integrity, 3), ICE)
		Style.instrument(self, Vector2(174, y), "%d%%" % _integrity, 21, WHITE)
		if _loss_points > 0:
			var t := _loss_age / LOSS_DURATION
			var fall := 0.0 if _reduced else 60.0 * t * t
			var at := Vector2(237, y + fall)
			var alpha := 1.0 - smoothstep(0.50, 1.0, t)
			var loss := "-%d" % _loss_points
			Style.instrument(self, at + Vector2(1, 2), loss, 26, Color(0.12, 0.02, 0.02, alpha))
			Style.instrument(self, at, loss, 26, Color(1.0, 0.22, 0.18, alpha))

	_draw_weapons(inset, scale_xy)
	draw_set_transform(size - inset, 0.0, scale_xy)
	_battery_fill.position = size - inset
	_battery_fill.scale = scale_xy
	_draw_battery()


func _draw_weapons(inset: Vector2, scale_xy: Vector2) -> void:
	# Reserve the Safe notice's space even while hidden so the tray never jumps.
	var slot := WeaponReadout.SLOT * scale_xy
	var wrap: bool = _weapons.size() > 2 and inset.x + _weapons.size() * slot.x > %SafeChip.position.x
	for i in _weapons.size():
		var column := i % 2 if wrap else i
		var top := wrap and i < 2
		var at := Vector2(inset.x + column * slot.x, size.y - inset.y - (slot.y if top else 0.0))
		draw_set_transform(at, 0.0, scale_xy)
		_weapons[i].draw(self)
		if i + 1 < _weapons.size() and (not wrap or column == 0):
			var x := WeaponReadout.SLOT.x - 9.0
			draw_line(Vector2(x, -11), Vector2(x, 11), Color(WHITE, 0.45), 1.0)


func _battery_color() -> Color:
	return LOW if _battery < 20 and not _solar else GOLD


func _draw_battery() -> void:
	if _battery < 0:
		return
	var color := _battery_color()
	var label := "BATTERY  /  CHARGING" if _solar else "BATTERY"
	Style.instrument(self, Vector2(-240, -22), label, 18, color, 240)
	Style.instrument(self, Vector2(-61, 8), "%d%%" % _battery, 25, WHITE, 61)
	if _solar:
		var sun := Vector2(-233, 0)
		draw_circle(sun, 6.0, GOLD, false, 1.5, true)
		for i in 8:
			var axis := Vector2.from_angle(i * TAU / 8.0)
			draw_line(sun + axis * 10, sun + axis * 14, GOLD, 1.5, true)
	else:
		draw_rect(Rect2(-245, -7, 22, 14), color, false, 1.3)
		draw_rect(Rect2(-221, -3, 3, 6), color)
	_draw_segments(self, 100, Color(color, 0.27))


func _draw_battery_fill() -> void:
	_draw_segments(_battery_fill, _battery, _battery_color())


func _draw_segments(canvas: CanvasItem, percent: int, color: Color) -> void:
	for i in 10:
		var fill := minf((percent - i * 10) * 1.1, 11.0)
		if fill <= 0.0:
			break
		var x := -207 + i * 14
		# All four vertices share a bar index and the extent of the visible fill.
		var segment := Vector2(i, percent * 0.1)
		canvas.draw_colored_polygon(PackedVector2Array([
			Vector2(x, -4), Vector2(x + fill, -4), Vector2(x + fill - 3, 4), Vector2(x - 3, 4)
		]), color, PackedVector2Array([segment, segment, segment, segment]))
