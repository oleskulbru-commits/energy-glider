extends Control

## One pooled HUD marker. Only the silhouette is framed here. Weapons still
## shoot at their own closest point on the target's collision shape.
const LOCK_SEC := 0.13
const HIT_SEC := 0.10
const RELEASE_SEC := 0.10
const DESTROY_SEC := 0.18
const MIN_HALF := Vector2(28, 19)
const MAX_HALF := Vector2(86, 62)
const MINT := Color("76ffac")
const AUTO := Color("7fc79b")
const TICK := Color("e6ffec")
const OUTLINE := Color("142731de")
const GOLD := Color("ffd638")
const SIDES := [-1, 1]

var target_id := 0
var target: Node3D
var tracked := false
var _anchor := Vector3.ZERO
var _half_m := Vector2.ONE
var _lift := 0.0
var _age := 0.0
var _lost := 0.0
var _hit_left := 0.0
var _critical := false
var _destroyed := false
var _aimed := false
var _half_px := Vector2.ZERO
var _ink := MINT
var _tick := Color.WHITE
var _tick_length := 0
var _stroke := 3


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_NEAREST
	hide()


func acquire(enemy: Node3D, aiming: bool) -> void:
	target = enemy
	target_id = enemy.get_instance_id()
	_aimed = aiming
	_age = 0.0
	_lost = 0.0
	_hit_left = 0.0
	_critical = false
	_destroyed = false
	_lift = 0.0
	# Approximate visible half-extents once per lock. Crawler legs extend
	# well beyond the capsule and drones are flatter than their box.
	if enemy is CombatDrone:
		_half_m = Vector2(0.5, 0.28) * CombatDrone.body_size_m()
	elif enemy is SunEater:
		_half_m = Vector2(SunEater.RADIUS_M, SunEater.HEIGHT_M * 0.5)
	elif enemy is SunEaterFinger:
		_half_m = Vector2(SunEaterFinger.RADIUS_M, SunEaterFinger.HEIGHT_M * 0.5)
	elif enemy is NightScarab:
		_half_m = Vector2(NightScarab.PILL_MESH_RADIUS, NightScarab.PILL_MESH_HEIGHT * 0.5)
	elif enemy is LeaperPill:
		_half_m = Vector2(0.8, 0.65)
	else:
		var mult := ChargerPill.CRAWLER_VISUAL_SCALE_MULT if enemy is ChargerPill else 1.0
		_half_m = Vector2(1.28, 0.82) * mult
		_lift = 0.45 * mult
	if enemy is SwarmPill:
		enemy.damage_confirmed.connect(_on_hit)
	_anchor = _center()


func release() -> void:
	if is_instance_valid(target) and target is SwarmPill:
		target.damage_confirmed.disconnect(_on_hit)
	target_id = 0
	target = null
	tracked = false
	hide()


func _center() -> Vector3:
	if target is SwarmPill:
		return target.hit_center() + Vector3.UP * _lift
	return target.global_position


func has_visible_lock() -> bool:
	return (
		visible and _aimed and not _destroyed and _lost == 0.0
		and _age >= LOCK_SEC and get_viewport_rect().has_point(position)
	)


func _on_hit(critical: bool, lethal: bool) -> void:
	if _lost > 0.0 and not tracked:
		return
	# Keep a simultaneous normal hit from erasing a critical flash.
	_critical = critical or (_critical and _hit_left > 0.0)
	_hit_left = HIT_SEC
	_age = LOCK_SEC
	_lost = 0.0
	_destroyed = lethal
	_anchor = _center()


func advance(camera: Camera3D, delta: float, aiming: bool, reduced: bool, pixels: Vector2) -> void:
	if tracked and not _destroyed and is_instance_valid(target) and not target.is_queued_for_deletion():
		_lost = 0.0
		_aimed = aiming
		_anchor = _center()
	else:
		_lost += delta
		if _age == 0.0 or _lost >= (DESTROY_SEC if _destroyed else RELEASE_SEC):
			release()
			return
	tracked = false
	_age = minf(_age + delta, LOCK_SEC)
	var hit := _hit_left / HIT_SEC
	_hit_left = maxf(0.0, _hit_left - delta)
	if camera.is_position_behind(_anchor):
		hide()
		return
	_project(camera, pixels, hit, reduced)


func _project(camera: Camera3D, pixels: Vector2, hit: float, reduced: bool) -> void:
	var center := camera.unproject_position(_anchor)
	var px_per_m := center.distance_to(camera.unproject_position(_anchor + camera.global_basis.x))
	var extent := _half_m * px_per_m
	# The 100 m boss can fill the entire view. Frame the visible section
	# of its trunk instead of parking the lock above the screen.
	if _half_m.y >= SunEaterFinger.HEIGHT_M * 0.5:
		var bottom := minf(center.y + extent.y, get_viewport_rect().size.y)
		var top := maxf(center.y - extent.y, 0.0)
		if bottom <= top:
			hide()
			return
		center.y = (top + bottom) * 0.5
		extent.y = (bottom - top) * 0.5
	extent = (extent + Vector2(6, 6)).clamp(MIN_HALF, MAX_HALF)
	var entry := 1.0 - _age / LOCK_SEC
	var fade := _lost / (DESTROY_SEC if _destroyed else RELEASE_SEC)
	if not reduced:
		extent *= 1.0 + 0.28 * entry * entry - hit * (0.10 if _critical else 0.06)
		if _destroyed:
			extent *= 1.0 + 0.34 * fade
	# Canvas stretch is fractional at 720p. Snap the strokes in actual
	# display pixels so the outline doesn't blink as the camera moves.
	scale = Vector2.ONE / pixels
	position = (center * pixels).round() * scale
	var opacity := 1.0 - (fade * fade if _destroyed else fade)
	modulate.a = minf(1.0, _age * 3.0 / LOCK_SEC) * opacity
	show()
	_update_style((extent * pixels).round().max(Vector2(18, 13)), pixels.y, hit, reduced)


func _update_style(extent: Vector2, density: float, hit: float, reduced: bool) -> void:
	var flash := GOLD if _critical else Color.WHITE
	var strength := minf(1.0, hit * 1.75)
	var ink := (MINT if _aimed else AUTO).lerp(flash, strength)
	var tick := (TICK if _aimed else AUTO).lerp(flash, strength)
	var stroke := maxi(2, roundi(2.5 * density))
	var length := 0 if reduced else roundi(hit * (3 if _critical else 2) * stroke)
	if extent != _half_px or ink != _ink or tick != _tick or length != _tick_length or stroke != _stroke:
		_half_px = extent
		_stroke = stroke
		_ink = ink
		_tick = tick
		_tick_length = length
		queue_redraw()


func _draw() -> void:
	# Integer rectangles batch together. Moving a settled lock only changes
	# the Control transform, so it doesn't need to rebuild its drawing.
	var steps := 3 if _half_px.y >= 9 * _stroke else 2
	var arm := minf(5 * _stroke, _half_px.y - (steps + 2) * _stroke)
	var outline := maxi(1, roundi(_stroke / 3.0))
	for layer in 2:
		var border := outline if layer == 0 else 0
		var color := OUTLINE if border else _ink
		for x in SIDES:
			for y in SIDES:
				var sign_xy := Vector2(x, y)
				for step in steps + 1:
					var corner := (_half_px - Vector2(step, steps - step) * _stroke) * sign_xy
					var segment := Vector2(arm if step == steps else _stroke, arm if step == 0 else _stroke)
					var rect := Rect2(corner, -segment * sign_xy).abs()
					draw_rect(rect.grow(border), color)
			var edge := Vector2(x * (_half_px.x + 2), -floorf(_stroke * 0.5))
			var dash := Rect2(edge, Vector2(-x * (_stroke * 3 + _tick_length), _stroke)).abs()
			draw_rect(dash.grow(border), OUTLINE if border else _tick)
