extends MeshInstance3D

## The slug and ion streak share a quad. Flashes and dust live in the world
## so they can finish after the bullet leaves or changes direction.
const SandWake := preload("res://scripts/vfx/rifle_sand_wake.gd")
const TRACER_SEC := 0.0192
const Flash := preload("res://scripts/vfx/ballistic_flash.gd")

@export var wake_mesh: QuadMesh

var _wake: SandWake
var _origin: Vector3
var _start: Vector3
var _ray: Vector3
var _speed: float
var _length: float
var _target: Node3D
var _target_start: Vector3
var _lead_velocity: Vector3

@onready var _bullet := get_parent() as Node3D


func launch(origin: Vector3, direction: Vector3, speed: float, target: Node3D) -> void:
	top_level = true
	_speed = speed
	var muzzle := Flash.muzzle_position(origin, direction, get_viewport().get_camera_3d())
	# Only the luminous streak is short. The sand records the whole flight.
	_length = clampf(speed * TRACER_SEC, 0.72, 1.8)
	_start_leg(muzzle, direction, target)
	Flash.spawn(_bullet.get_parent(), muzzle, _ray.normalized(), true, false, false)


func _start_leg(start: Vector3, direction: Vector3, target: Node3D) -> void:
	_origin = _bullet.global_position
	_start = start
	global_position = start
	transparency = 0.0
	set_instance_shader_parameter(&"tail_world", start)
	if is_instance_valid(_wake) and not _wake.is_queued_for_deletion():
		_wake.begin_leg(start)
	else:
		var field := get_tree().get_first_node_in_group("wind_field") as WindField
		var wind := field.get_wind_at(start) if field else Vector3.ZERO
		if wind.length_squared() > 0.01:
			_wake = SandWake.new()
			_bullet.add_sibling(_wake)
			_wake.start(start, wind, wake_mesh)

	_ray = direction
	_target = target
	_lead_velocity = Vector3.ZERO
	if not is_instance_valid(target):
		return
	# Lead once. The gameplay projectile can still correct for evasive movement.
	_target_start = target.global_position
	var aim := WeaponTargeting.lock_point(target, _origin)
	var distance := _origin.distance_to(aim)
	if distance < 0.01:
		return
	if target is CharacterBody3D:
		var velocity := (target as CharacterBody3D).velocity
		var axis := (aim - _origin) / distance
		var sideways := velocity.slide(axis)
		var along_sq := _speed * _speed - sideways.length_squared()
		if along_sq > 0.0:
			var closing := sqrt(along_sq) - velocity.dot(axis)
			if closing > 0.0:
				_lead_velocity = velocity
				aim += velocity * (distance / closing)
	# Cover the muzzle-to-lock line in the same travel time as the collision body.
	var flight := _origin.distance_to(aim)
	if flight > 0.01 and (aim - start).dot(direction) > 0.0:
		_ray = (aim - start) / flight


func _physics_process(_delta: float) -> void:
	if _bullet.is_queued_for_deletion() or transparency >= 1.0:
		return
	var travel := _origin.distance_to(_bullet.global_position)
	# If the lock suddenly changes course, let the tracer burn out before
	# the actual hit flash. Never steer the visible slug sideways.
	if is_instance_valid(_target):
		var expected := _target_start + _lead_velocity * (travel / _speed)
		var miss := (_target.global_position - expected).cross(_ray.normalized()).length()
		transparency = maxf(transparency, smoothstep(0.55, 1.45, miss))
	global_position = _start + _ray * travel
	set_instance_shader_parameter(&"tail_world", global_position.move_toward(_start, _length))
	if is_instance_valid(_wake) and transparency < 0.5:
		_wake.extend_to(global_position)


func impact(point: Vector3, direction: Vector3, critical: bool, next_target: Node3D) -> void:
	# Don't drag the last wisp sideways if the target dodged after launch.
	if is_instance_valid(_wake) and transparency < 0.5:
		var remaining := (point - global_position).project(_ray)
		if remaining.dot(_ray) > 0.0:
			_wake.extend_to(global_position + remaining)
	if next_target:
		_start_leg(point, direction, next_target)
	Flash.spawn(_bullet.get_parent(), point, _ray.normalized(), false, critical, next_target != null)
