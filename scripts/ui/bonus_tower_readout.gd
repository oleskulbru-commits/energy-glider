extends Control

## A north-up locator. The ping gives a bearing immediately, but only a
## successful scan reveals range, attacker and reward. Keep those fields
## empty on a failed scan, including after the readout shrinks.
const Style := preload("res://scripts/ui/flight_hud_style.gd")
const ICE := Color("9befff")
const WHITE := Color("fff9e9")
const GOLD := Color("ffdc98")
const ALERT := Color("ffac8a")
const STEPS := 32

var _fade := GradientTexture2D.new()
var _north := true
var _progress := -1
var _range := ""
var _attacker := ""
var _reward := ""
var _pinned := false


func _ready() -> void:
	_fade.width = 128
	_fade.height = 2
	_fade.fill_to = Vector2.RIGHT
	_fade.gradient = Gradient.new()
	_fade.gradient.offsets = PackedFloat32Array([0.0, 0.73, 1.0])
	_fade.gradient.colors = PackedColorArray([Color("09182ba6"), Color("09182b94"), Color("09182b00")])


func ping(north: bool) -> void:
	_north = north
	_progress = -1
	_range = ""
	_attacker = ""
	_reward = ""
	_pinned = false
	show()
	queue_redraw()


func scan(fraction: float) -> void:
	var step := clampi(floori(fraction * STEPS), 0, STEPS - 1)
	if _progress != step:
		_progress = step
		queue_redraw()


func report(world_seed: int, entry: Dictionary, failed: bool) -> void:
	_progress = STEPS
	if failed:
		_attacker = ""
		_range = ""
		_reward = ""
	else:
		var plan := BonusTowerPlanner.garrison_plan(world_seed, int(entry["level"]))
		_attacker = BonusTowerPlanner.attacker_label(plan["kind"])
		_range = BonusTowerPlanner.distance_label(int(entry["tier"])).to_upper()
		var count := int(entry["offer_count"])
		_reward = "%d UPGRADE%s" % [count, "" if count == 1 else "S"]
	queue_redraw()


func pin() -> void:
	_pinned = true
	queue_redraw()


func set_layout(unit: float, factor: float) -> void:
	position = Vector2(38, 50 + 66 * factor) * unit
	scale = Vector2.ONE * unit * factor
	queue_redraw()


func _draw() -> void:
	var cy := 20.0 if _pinned else 34.0
	var inset := position.x / scale.x
	draw_texture_rect(_fade, Rect2(-inset, 0, 390 + inset, cy * 2), false)
	var center := Vector2(17, cy)
	var dir := Vector2(-1, -1 if _north else 1).normalized()
	var radius := 13.0 if _pinned else 17.0
	draw_circle(center, radius, Color(ICE, 0.75), false, 1.1, true)
	for i in 4:
		var axis := Vector2.from_angle(i * PI * 0.5)
		draw_line(center + axis * (radius - 3), center + axis * (radius + 3), ICE, 1.0, true)
	draw_line(center, center + dir * radius, ICE, 1.0, true)
	draw_arc(center, radius, dir.angle() - 0.35, dir.angle() + 0.35, 10, ICE, 2.0, true)
	draw_circle(center + dir * radius * 0.7, 2.4, WHITE, true, -1, true)

	var y := 26.0
	var bearing := "NW" if _north else "SW"
	if _pinned:
		Style.instrument(self, Vector2(46, y), "BONUS", 17, ICE)
		Style.instrument(self, Vector2(108, y), bearing, 19, WHITE)
		if _range.is_empty():
			Style.instrument(self, Vector2(151, y), "NO SIGNAL", 17, GOLD)
		else:
			Style.instrument(self, Vector2(151, y), _range, 17, WHITE)
			Style.instrument(self, Vector2(236, y), _reward, 17, GOLD)
		return

	Style.instrument(self, Vector2(50, y), "BONUS TOWER", 20, ICE)
	draw_line(Vector2(182, 12), Vector2(182, 27), Color(ICE, 0.55), 1.0)
	Style.instrument(self, Vector2(196, y), bearing, 21, WHITE)
	if _progress < STEPS:
		Style.instrument(self, Vector2(50, 53), "SIGNAL FOUND" if _progress < 0 else "SCANNING", 17, WHITE)
		if _progress >= 0:
			draw_line(Vector2(149, 47), Vector2(307, 47), Color(ICE, 0.3), 1.0)
			draw_line(Vector2(149, 47), Vector2(149 + 158.0 * _progress / STEPS, 47), ICE, 1.5)
		return

	draw_polyline(PackedVector2Array([Vector2(50, 53), Vector2(57, 40),
		Vector2(64, 53), Vector2(50, 53)]), ALERT, 1.1, true)
	draw_line(Vector2(57, 45), Vector2(57, 49), ALERT, 1.3)
	draw_circle(Vector2(57, 51), 0.8, ALERT)
	if _range.is_empty():
		Style.instrument(self, Vector2(71, 53), "UNDER ATTACK", 17, ALERT)
		Style.instrument(self, Vector2(219, 53), "SCAN FAILED", 17, WHITE)
		return
	Style.instrument(self, Vector2(236, y), _range, 18, WHITE)
	Style.instrument(self, Vector2(71, 53), _attacker + " attacking", 17, WHITE)
	draw_polyline(PackedVector2Array([Vector2(219, 51), Vector2(225, 45),
		Vector2(231, 51)]), GOLD, 1.4, true)
	Style.instrument(self, Vector2(238, 53), _reward, 17, GOLD)
