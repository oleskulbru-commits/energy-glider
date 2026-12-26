extends Control

## One pooled lock icon per enemy. The diamond marks the visual centre.
## Weapons still aim at their closest point on the target's collision shape.
const LOCK_SEC := 0.13
const HIT_SEC := 0.10
const RELEASE_SEC := 0.10
const DESTROY_SEC := 0.18
const MIN_HALF := Vector2(28, 19)
const MAX_HALF := Vector2(86, 62)
const RETICLE := preload("res://shaders/aim_bracket.gdshader")
const MINT := Color("8affd3")
const GOLD := Color("ffcf80")

static var _shared_material: ShaderMaterial

var target_id := 0
var target: Node3D
var tracked := false
var _pending_mask := 0
var _weapon_mask := 0
var _anchor := Vector3.ZERO
var _half_m := Vector2.ONE
var _lift := 0.0
var _age := 0.0
var _lost := 0.0
var _hit_left := 0.0
var _critical := false
var _destroyed := false
# Aim mode gates the lock sound. Both modes draw the same reticle.
var _aimed := false
var _half_px := Vector2.ZERO
var _hud_scale := 0.0
var _cues := Vector2.ZERO


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = TEXTURE_FILTER_NEAREST
	if not _shared_material:
		_shared_material = ShaderMaterial.new()
		_shared_material.shader = RETICLE
	material = _shared_material
	hide()


func track_weapon(bit: int) -> void:
	tracked = true
	_pending_mask |= bit


func acquire(enemy: Node3D, aiming: bool) -> void:
	_pending_mask = 0
	_weapon_mask = 0
	set_instance_shader_parameter(&"weapon_mask", 0)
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
	# Preserve the last colours through hit flashes and release fades.
	if _pending_mask != 0 and _pending_mask != _weapon_mask:
		_weapon_mask = _pending_mask
		set_instance_shader_parameter(&"weapon_mask", _weapon_mask)
	_pending_mask = 0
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
	# Keep the reticle in display pixels under fractional canvas stretch.
	var viewport_width := maxf(1.0, get_viewport_rect().size.x)
	var peripheral := smoothstep(0.25, 0.5, absf(center.x / viewport_width - 0.5))
	scale = Vector2.ONE / pixels * (1.0 - 0.16 * peripheral)
	position = (center * pixels).round() / pixels
	var opacity := 1.0 - (fade * fade if _destroyed else fade)
	modulate.a = minf(1.0, _age * 3.0 / LOCK_SEC) * opacity * (1.0 - 0.22 * peripheral)
	show()
	_update_style((extent * pixels).round().max(Vector2(18, 13)), pixels.y, hit, reduced)


func _update_style(extent: Vector2, density: float, hit: float, reduced: bool) -> void:
	# One small quad per pooled marker. Tracking only moves the Control.
	if extent != _half_px:
		_half_px = extent
		set_instance_shader_parameter(&"half_size", extent)
	if density != _hud_scale:
		_hud_scale = density
		set_instance_shader_parameter(&"hud_scale", density)
		queue_redraw()
	var flash := GOLD if _critical else Color.WHITE
	self_modulate = MINT.lerp(flash, minf(1.0, hit * 1.75))
	var kick := 0.0 if reduced else hit * (1.5 if _critical else 1.0)
	var progress := 1.0 if reduced else _age / LOCK_SEC
	var cues := Vector2(progress, kick)
	if cues != _cues:
		_cues = cues
		set_instance_shader_parameter(&"cues", cues)


func _draw() -> void:
	# Leave room for the open chevrons and their fringe at any HUD scale.
	var bounds := (Vector2(76, 36) * _hud_scale).ceil()
	draw_rect(Rect2(-bounds, bounds * 2.0), Color.WHITE)
