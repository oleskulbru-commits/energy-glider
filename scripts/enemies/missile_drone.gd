class_name MissileDrone
extends "res://scripts/enemies/combat_drone.gd"

## Blue drone. Fires a staggered lofted hail using drone_missile_projectile.tscn.

const GroundReticleScript = preload("res://scripts/enemies/ground_reticle.gd")
const DroneRocketScript = preload("res://scripts/enemies/drone_rocket.gd")
const SceneUtilScript := preload("res://scripts/util/scene_util.gd")

const ROCKET_COUNT_MIN := 30
const ROCKET_COUNT_MAX := 40
const ROCKET_DAMAGE := 10
const LEAD_SEC := DroneRocketScript.STRAIGHT_SEC + DroneRocketScript.FLIGHT_SEC
const SPREAD_RADIUS_GROUND_M := 4.0
const SPREAD_RADIUS_AIR_M := 4.0
const AIR_VOLLEY_CENTER_JITTER_MIN_M := 2.0
const AIR_VOLLEY_CENTER_JITTER_MAX_M := 4.0
const HAIL_COOLDOWN_SEC := 7.0
const SIEGE_ROCKET_COUNT := 8
const STAGGER_SEC := 0.1
const SPAWN_SLOT_COUNT := 6
const AIM_FACE_XFADE_SEC := 0.4
# Leave room for the luminous edges and the projection on a slope.
const LANDING_GAP_M := 2.0 * GroundReticleScript.MARKER_RADIUS_M + 1.0
const GOLDEN_ANGLE := 2.39996323
# Alternate opposite sides and rows of the six-tube launcher.
const GROUND_BARRELS := [0, 5, 1, 3, 2, 4]

var _cooldown_left := 1.5
var _rng_hail := RandomNumberGenerator.new()
var _pending_offsets: Array[Vector3] = []
var _stagger_left := 0.0
var _firing_hail := false
var _hail_center_bias := Vector3.ZERO
var _hail_rockets_fired := 0
var _aim_face_xfade_left := 0.0
var _aim_face_from_basis := Basis.IDENTITY


func _ready() -> void:
	_cube_color = Color(0.15, 0.45, 0.95)
	super._ready()
	add_to_group("missile_drone")
	_rng_hail.randomize()


func _update_weapons(delta: float) -> void:
	if garrisoned and not _garrison_aggroed:
		_tick_shield_siege(delta)
		return
	if _firing_hail:
		if not _has_clear_aim():
			# Keep the cooldown and any rockets already in flight.
			EnemyAudio.stop(self, &"drone_lock")
			_cancel_hail()
			return
		_tick_stagger(delta)
		return
	_cooldown_left = maxf(_cooldown_left - delta, 0.0)
	if _cooldown_left > 0.0:
		return
	# Hail while within weapon range (including after the player passes).
	if not can_fire_weapons():
		return
	_begin_hail()
	_cooldown_left = HAIL_COOLDOWN_SEC


func reset_garrison_weapons() -> void:
	_cooldown_left = 0.0
	_cancel_hail()


func _cancel_hail() -> void:
	if _skin_vfx:
		_skin_vfx.set_ready_tube(-1)
	_firing_hail = false
	_pending_offsets.clear()
	_stagger_left = 0.0
	_aim_face_xfade_left = 0.0


func _tick_shield_siege(delta: float) -> void:
	if _firing_hail:
		_tick_stagger(delta)
		return
	_cooldown_left = maxf(_cooldown_left - delta, 0.0)
	if _cooldown_left > 0.0:
		return
	if garrison_shield() == null:
		return
	_begin_hail(SIEGE_ROCKET_COUNT)
	_cooldown_left = HAIL_COOLDOWN_SEC


func _begin_hail(count_override: int = 0) -> void:
	var count := count_override if count_override > 0 else _rng_hail.randi_range(ROCKET_COUNT_MIN, ROCKET_COUNT_MAX)
	_pending_offsets = impact_offsets_around(count, SPREAD_RADIUS_GROUND_M, _rng_hail)
	var bias_angle := _rng_hail.randf() * TAU
	var bias_dist := _rng_hail.randf_range(
		AIR_VOLLEY_CENTER_JITTER_MIN_M,
		AIR_VOLLEY_CENTER_JITTER_MAX_M
	)
	_hail_center_bias = Vector3(cos(bias_angle) * bias_dist, 0.0, sin(bias_angle) * bias_dist)
	_firing_hail = true
	if not garrisoned or _garrison_aggroed:
		EnemyAudio.follow(self, &"drone_lock")
	_stagger_left = AIM_FACE_XFADE_SEC
	_hail_rockets_fired = 0
	_begin_aim_face_xfade()
	if _skin_vfx:
		_skin_vfx.set_ready_tube(0)


func _next_launch_slot(ground_shot: bool) -> int:
	var slot := _hail_rockets_fired % SPAWN_SLOT_COUNT
	return GROUND_BARRELS[slot] if ground_shot else slot


func _weapon_origin(_at: Vector3) -> Vector3:
	var slot := _next_launch_slot(not uses_air_targeting()) if _firing_hail else 0
	return _get_spawn_slot_transform(slot).origin


func _tick_stagger(delta: float) -> void:
	if _pending_offsets.is_empty():
		_firing_hail = false
		if _skin_vfx:
			_skin_vfx.set_ready_tube(-1)
		return
	_stagger_left = maxf(_stagger_left - delta, 0.0)
	if _stagger_left > 0.0:
		return
	_fire_next_rocket()
	if _skin_vfx:
		var siege := garrisoned and not _garrison_aggroed
		var next := _next_launch_slot(not siege and not uses_air_targeting())
		_skin_vfx.set_ready_tube(next if _firing_hail else -1)


func _fire_next_rocket() -> void:
	if _pending_offsets.is_empty():
		_firing_hail = false
		return
	var offset: Vector3 = _pending_offsets.pop_front()
	var parent := SceneUtilScript.world_parent(get_tree(), self)
	var rocket = DroneRocketScript.new()
	parent.add_child(rocket)
	var siege := garrisoned and not _garrison_aggroed
	var ground_shot := not siege and not uses_air_targeting()
	var slot_index := _next_launch_slot(ground_shot)
	var spawn_transform := _get_spawn_slot_transform(slot_index)
	_hail_rockets_fired += 1
	if siege:
		var impact := _shield_siege_aim()
		impact += offset * 0.12
		rocket.launch_to_air_point(spawn_transform.origin, impact, spawn_transform)
	elif not ground_shot:
		var lead := _lead_point_3d()
		var air_offset := air_offset_from_ground(offset, _rng_hail)
		var impact := lead + _hail_center_bias + air_offset
		rocket.launch_to_air_point(spawn_transform.origin, impact, spawn_transform)
	else:
		var impact := _clear_landing(_lead_point(), offset)
		# Fan the outer tubes apart and send the upper row over the lower one.
		var yaw := deg_to_rad(15.0) * (slot_index % 3 - 1)
		var pitch := deg_to_rad(-32.0 if slot_index < 3 else -2.0)
		var fan := Basis.from_euler(Vector3(pitch, yaw, 0.0))
		spawn_transform.basis = spawn_transform.basis.orthonormalized() * fan
		rocket.launch_from_drone(spawn_transform.origin, impact, _terrain, spawn_transform)
		# A top-level marker stays on the dune and exits with its own rocket.
		var reticle = GroundReticleScript.new()
		rocket.add_child(reticle)
		reticle.place(impact, rocket.flight_duration(), _terrain)
	_stagger_left = STAGGER_SEC
	if _pending_offsets.is_empty():
		_firing_hail = false


func _clear_landing(lead: Vector3, offset: Vector3) -> Vector3:
	# Check all drones in this world, including missiles outliving their launcher.
	var occupied := PackedVector2Array()
	var world := get_world_3d()
	for marker: GroundReticle in get_tree().get_nodes_in_group(GroundReticleScript.ACTIVE_GROUP):
		if marker.get_world_3d() == world and not marker.is_queued_for_deletion():
			var p := marker.global_position
			occupied.append(Vector2(p.x, p.z))
	var center := Vector2(lead.x, lead.z)
	var aim := Vector2(offset.x, offset.z)
	# Keep the original shot if free. On conflict, spiral out from the
	# predicted position until the first opening in the active warnings.
	var phase := aim.angle()
	var i := 0
	while not _has_room(center + aim, occupied):
		var radius := GroundReticleScript.MARKER_RADIUS_M * 0.5 * sqrt(float(i))
		aim = Vector2.from_angle(phase + i * GOLDEN_ANGLE) * radius
		i += 1
	return lead + Vector3(aim.x, 0.0, aim.y)


static func _has_room(point: Vector2, occupied: PackedVector2Array) -> bool:
	for p in occupied:
		if point.distance_squared_to(p) < LANDING_GAP_M * LANDING_GAP_M:
			return false
	return true


func _get_spawn_slot(slot_index: int) -> Node3D:
	var slot_name := "Missile %d" % (slot_index + 1)
	var slot := find_child(slot_name, true, false) as Node3D
	if slot != null:
		return slot
	var visual := get_node_or_null("Visual")
	if visual == null:
		return null
	return visual.find_child("Missile_Projectile_%d" % (slot_index + 1), true, false) as Node3D


func _get_spawn_slot_transform(slot_index: int) -> Transform3D:
	var slot := _get_spawn_slot(slot_index)
	if slot != null:
		return slot.global_transform
	return global_transform


func _face_heading(delta: float) -> void:
	if garrisoned and not _garrison_aggroed:
		super._face_heading(delta)
		return
	if _firing_hail:
		_apply_aim_facing(delta)
		return
	super._face_heading(delta)


func _begin_aim_face_xfade() -> void:
	_aim_face_from_basis = global_transform.basis
	_aim_face_xfade_left = AIM_FACE_XFADE_SEC


func _apply_aim_facing(delta: float) -> void:
	var forward := _aim_forward_xz()
	if forward.length_squared() < 0.0001:
		super._face_heading(delta)
		return
	var target_basis := Basis.looking_at(forward, Vector3.UP).orthonormalized()
	if _aim_face_xfade_left > 0.0:
		_aim_face_xfade_left = maxf(_aim_face_xfade_left - maxf(delta, 0.0), 0.0)
		var weight := 1.0 - (_aim_face_xfade_left / AIM_FACE_XFADE_SEC)
		global_transform.basis = _aim_face_from_basis.slerp(
			target_basis,
			smoothstep(0.0, 1.0, weight)
		)
		return
	global_transform.basis = global_transform.basis.slerp(
		target_basis,
		minf(FACE_SLERP_RATE * maxf(delta, 0.0), 1.0)
	)


func _aim_forward_xz() -> Vector3:
	if _target == null or not is_instance_valid(_target):
		return Vector3.ZERO
	var aim := _lead_point_3d() if uses_air_targeting() else _lead_point()
	var to := Vector3(aim.x - global_position.x, 0.0, aim.z - global_position.z)
	if to.length_squared() < 0.0001:
		return Vector3.ZERO
	return to.normalized()


func _target_velocity() -> Vector3:
	if _target is GliderPlayer:
		return (_target as GliderPlayer).linear_velocity
	if _target is CharacterBody3D:
		return (_target as CharacterBody3D).velocity
	if _target is RigidBody3D:
		return (_target as RigidBody3D).linear_velocity
	return Vector3.ZERO


func _lead_point() -> Vector3:
	var player := _target.global_position
	var vel := _target_velocity()
	var horiz := Vector3(vel.x, 0.0, vel.z)
	var lead := player + horiz * LEAD_SEC
	if _terrain != null:
		lead.y = _terrain.sample_height(lead.x, lead.z)
	else:
		lead.y = player.y
	return lead


func _lead_point_3d() -> Vector3:
	var player := _target.global_position
	var vel := _target_velocity()
	return player + vel * LEAD_SEC


## Scattered disc offsets so hail impacts do not form a visible ring pattern.
static func impact_offsets_around(
	count: int,
	radius_m: float,
	rng: RandomNumberGenerator
) -> Array[Vector3]:
	var offsets: Array[Vector3] = []
	var n := maxi(count, 1)
	for _i in n:
		var angle := rng.randf() * TAU
		var radial := radius_m * sqrt(rng.randf())
		var z_stretch := rng.randf_range(0.65, 0.95)
		var x := cos(angle) * radial
		var z := sin(angle) * radial * z_stretch
		offsets.append(Vector3(x, 0.0, z))
	_shuffle_offsets(offsets, rng)
	return offsets


static func _shuffle_offsets(offsets: Array[Vector3], rng: RandomNumberGenerator) -> void:
	for i in range(offsets.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Vector3 = offsets[i]
		offsets[i] = offsets[j]
		offsets[j] = tmp


static func air_offset_from_ground(offset: Vector3, rng: RandomNumberGenerator) -> Vector3:
	var air_scale := SPREAD_RADIUS_AIR_M / SPREAD_RADIUS_GROUND_M
	var y := rng.randf_range(-0.5, 0.5) * SPREAD_RADIUS_AIR_M
	return Vector3(offset.x * air_scale, y, offset.z * air_scale)


static func air_impact_offsets_around(
	count: int,
	radius_m: float,
	rng: RandomNumberGenerator
) -> Array[Vector3]:
	var offsets: Array[Vector3] = []
	for offset in impact_offsets_around(count, SPREAD_RADIUS_GROUND_M, rng):
		var air := air_offset_from_ground(offset, rng)
		var flat := Vector3(air.x, 0.0, air.z)
		if flat.length() > radius_m + 0.01:
			air = air * (radius_m / flat.length())
		offsets.append(air)
	return offsets


static func impact_points_around(
	center: Vector3,
	count: int,
	radius_m: float,
	rng: RandomNumberGenerator
) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for offset in impact_offsets_around(count, radius_m, rng):
		points.append(center + offset)
	return points
