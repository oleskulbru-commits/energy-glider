extends Control

## Fixed flight information. Only changes to the displayed values redraw it.
const Style := preload("res://scripts/ui/flight_hud_style.gd")
const WHITE := Color("fff9e9")
const GOLD := Color("ffdb91")
const ICE := Color("88ebff")
const LOW := Color("ff8969")
const SILHOUETTES := {
	&"rifle": [0,-5, 13,-5, 17,-9, 32,-9, 38,-6, 50,-6, 50,-3, 61,-3, 61,0, 48,0, 45,3, 33,3, 37,10, 30,10, 25,3, 20,3, 15,10, 9,10, 12,2, 0,6],
	&"laser": [2,-5, 11,-5, 17,-9, 38,-9, 44,-4, 57,-4, 57,-1, 47,-1, 47,2, 36,2, 28,6, 19,6, 11,11, 4,11, 9,3, 2,3],
	&"rocket": [3,-7, 44,-7, 53,-3, 53,3, 44,7, 28,7, 23,13, 17,13, 18,7, 3,7, 0,10, 0,-10],
	&"shotgun": [0,-4, 13,-4, 19,-8, 59,-8, 59,-3, 33,-3, 33,-1, 59,-1, 59,3, 49,3, 46,7, 33,7, 30,3, 23,3, 18,11, 10,11, 13,3, 0,8],
	&"tesla": [0,-6, 14,-6, 19,-10, 34,-10, 34,-6, 40,-6, 40,6, 29,6, 23,3, 18,10, 10,10, 14,3, 0,3],
}

var _edge := GradientTexture2D.new()
var _title := ""
var _integrity := -1
var _battery := -1
var _solar := false
var _weapons: Array[StringName] = []
var _levels: Array[int] = []
var _factor := 1.0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	_edge.width = 2
	_edge.height = 128
	_edge.fill_to = Vector2.DOWN
	_edge.gradient = Gradient.new()
	_edge.gradient.colors = PackedColorArray([Color("0711216d"), Color("07112100")])
	resized.connect(queue_redraw)


func set_hud_scale(factor: float) -> void:
	_factor = factor
	queue_redraw()


func set_mission(title: String, integrity: int) -> void:
	if _title != title or _integrity != integrity:
		_title = title
		_integrity = integrity
		queue_redraw()


func set_battery(ratio: float, solar: bool) -> void:
	var value := roundi(ratio * 100.0)
	if _battery != value or _solar != solar:
		_battery = value
		_solar = solar
		queue_redraw()


func set_loadout(state: RunUpgradeState) -> void:
	_weapons.clear()
	_levels.clear()
	for id in state.owned_weapon_ids():
		var family := StringName(id)
		_weapons.append(family)
		_levels.append(maxi(state.weapon_level(family), 1))
	queue_redraw()


func _draw() -> void:
	var unit := minf(size.x / 1280.0, size.y / 720.0)
	var scale_xy := Vector2.ONE * unit * _factor
	draw_texture_rect(_edge, Rect2(0, 0, size.x, 143.0 * scale_xy.y), false)
	draw_set_transform(size, PI)
	draw_texture_rect(_edge, Rect2(0, 0, size.x, 130.0 * scale_xy.y), false)

	var inset := Vector2(38, 50) * unit
	draw_set_transform(inset, 0.0, scale_xy)
	if not _title.is_empty():
		_polygon([0,14, 13,-13, 18,-13, 31,14, 27,14, 21,3, 10,3, 4,14], GOLD, true)
		draw_line(Vector2(0, 17), Vector2(32, 17), GOLD, 1.2)
		Style.instrument(self, Vector2(44, 9), _title, 26, WHITE)
	if _integrity >= 0:
		Style.instrument(self, Vector2(0, 46), "E.O.N.", 20, ICE)
		draw_rect(Rect2(62, 37, 100, 3), Color(ICE, 0.28))
		draw_rect(Rect2(62, 37, _integrity, 3), ICE)
		Style.instrument(self, Vector2(174, 46), "%d%%" % _integrity, 21, WHITE)

	# Leave the bottom center free for the E.O.N. tracker and shelter notices.
	for i in _weapons.size():
		draw_set_transform(Vector2(inset.x + i * 108 * scale_xy.x, size.y - inset.y), 0.0, scale_xy)
		_weapon(_weapons[i])
		Style.instrument(self, Vector2(71, 8), str(_levels[i]), 23, GOLD)
		if i + 1 < _weapons.size():
			draw_line(Vector2(96, -11), Vector2(96, 11), Color(WHITE, 0.45), 1.0)
	draw_set_transform(size - inset, 0.0, scale_xy)
	_draw_battery()


func _polygon(xy: Array, tint: Color, outline := false) -> void:
	var points := PackedVector2Array()
	for i in range(0, xy.size(), 2):
		points.append(Vector2(xy[i], xy[i + 1]))
	if outline:
		draw_colored_polygon(points, Color(tint, 0.23))
		points.append(points[0])
		draw_polyline(points, tint, 1.15, true)
	else:
		draw_colored_polygon(points, tint)


func _weapon(family: StringName) -> void:
	if not SILHOUETTES.has(family):
		Style.instrument(self, Vector2(0, 7), String(family).left(4).to_upper(), 18, WHITE)
		return
	_polygon(SILHOUETTES[family], WHITE, true)
	match family:
		&"rifle", &"laser":
			draw_rect(Rect2(19, -13, 15, 3), WHITE)
			if family == &"laser":
				draw_rect(Rect2(44, -4, 21, 2), ICE)
				draw_rect(Rect2(51, 1, 12, 2), ICE)
				_polygon([28,8, 37,5, 49,5, 40,10, 27,10], WHITE)
		&"rocket":
			draw_rect(Rect2(10, -12, 15, 3), WHITE)
			_polygon([56,-4, 62,0, 56,4], WHITE)
		&"tesla":
			_polygon([56,-13, 45,1, 52,1, 47,14, 63,-3, 55,-3, 62,-13], ICE)


func _draw_battery() -> void:
	if _battery < 0:
		return
	var color := LOW if _battery < 20 and not _solar else GOLD
	var label := "BATTERY  /  SOLAR" if _solar else "BATTERY"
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
	for i in 10:
		var x := -207 + i * 14
		_polygon([x,-4, x+11,-4, x+8,4, x-3,4], Color(color, 0.27))
		var fill := clampf((_battery - i * 10) * 1.1, 0, 11)
		if fill > 0:
			_polygon([x,-4, x+fill,-4, x+fill-3,4, x-3,4], color)
