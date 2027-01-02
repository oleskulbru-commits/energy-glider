class_name CombatDrone
extends SwarmPill

## Flying cube enemy. Kites ahead of the player; no melee contact.

const RunRandom := preload("res://scripts/game/run_random.gd")
const Clearance := preload("res://scripts/terrain/formation_clearance.gd")
const AutoRifleScript = preload("res://scripts/weapons/auto_rifle.gd")
const DroneHitSparkVfxScript := preload("res://scripts/vfx/drone_hit_spark_vfx.gd")
const DroneDamageSparkVfxScript := preload("res://scripts/vfx/drone_damage_spark_vfx.gd")
const DroneStreakVfxScript := preload("res://scripts/enemies/drone_streak_vfx.gd")
const DroneTypeFlareScript := preload("res://scripts/vfx/drone_type_flare.gd")
const DRONE_FRAGMENT_KIT := preload("res://assets/vfx/meshes/enemy_fragments/drone_fragments.glb")
const DESTRUCTION := preload("res://assets/vfx/explosions/presets/drone_destruction.tres")

const DRONE_MAX_HEALTH := 40
const WEAPON_RANGE_M := 40.0
const SPAWN_AHEAD_M := 400.0
const CRUISE_HEIGHT_M := 8.0
const HEIGHT_FOLLOW_RATE := 4.0
const KITE_HOLD_M := 40.0
const CUBE_SIZE_M := 1.4
const DRONE_SIZE_MULT := 4.0
# Enclose the hitbox even while banking or pitching toward a target.
const HULL_RADIUS_M := CUBE_SIZE_M * DRONE_SIZE_MULT * 0.5 * sqrt(3.0)
const HULL_GAP_M := 0.25
const CLIFF_LOOKAHEAD_SEC := 0.65
const CLIFF_PROBE_STEP_M := 2.0
const CLIFF_CLIMB_MPS := 80.0
const BASE_MOVE_SPEED_MPS := 15.0
const DRONE_MIN_LEVEL := 5
const AIR_TARGETING_ENTER_SEC := 1.0
const AIR_TARGETING_EXIT_SEC := 0.35
const FLIGHT_TURN_RATE_DEG := 72.0
const FLIGHT_SPEED_ACCEL_MPS2 := 40.0
const FACE_SLERP_RATE := 10.0
const HIT_SPARK_COUNT := 8
const HIT_SPARK_CRIT_COUNT := 12
const HIT_SPARK_KILL_COUNT := 14
const KILL_FRAGMENT_COUNT := 4
# Lateral spread, vertical kick (m/s) and tumble speed (rad/s). The two
# smoking pieces (0 and 2) peel away on opposite sides of the shot.
const WRECKAGE_ARCS := [
	Vector3(-1.0, 2.2, 3.0), Vector3(0.43, -1.25, 10.0),
	Vector3(1.0, -0.35, 6.25), Vector3(-0.43, 3.55, 14.0),
]
const HULL_PLATE_SCALE := 1.30
const HIT_SPARK_FALLBACK_COLOR := Color(1.6, 0.75, 0.2, 1.0)

enum FlyState { APPROACH, KITE, CATCH_UP }

var fly_state: int = FlyState.APPROACH
var _visual: Node3D
var _cube: MeshInstance3D
var _cube_color := Color(0.85, 0.15, 0.12)
var _airborne_time := 0.0
var _grounded_time := 0.0
var _flight_heading := Vector3(-1.0, 0.0, 0.0)
var _lead_xz := Vector2.INF
var _crest_xz := Vector2.ZERO
var _crest_height := -INF
var _waiting_for_cliffs := false
var invulnerable := false
var never_despawn := false
var _damage_sparks: GPUParticles3D

@onready var _skin_vfx := get_node_or_null("Visual/Body") as DroneStreakVfxScript


func _ready() -> void:
	add_to_group("swarm_pill")
	add_to_group("combat_drone")
	motion_mode = MOTION_MODE_FLOATING
	contact_damage = 0
	contact_radius_m = 0.0
	_max_health = DRONE_MAX_HEALTH
	_hp = get_max_health()
	_ensure_cube_visual()
	_ensure_box_hitbox()
	_apply_visual_scale()
	_apply_hitbox_scale()
	_collision_bottom_y = _compute_collision_bottom_y()
	_rng.randomize()


func configure(terrain: TerrainManager, target: Node3D, speed: float = BASE_MOVE_SPEED_MPS) -> void:
	_terrain = terrain
	_target = target
	move_speed = speed
	_snap_to_cruise_height(true, 0.0)
	_init_flight_heading_from_transform()
	EnemyAudio.follow(self, &"drone_engine")
	EnemyAudio.follow(self, &"drone_pursuit")


func bind_garrison(anchor: Vector3, tower_index: int = -1, shield: Node3D = null) -> void:
	super.bind_garrison(anchor, tower_index, shield)
	never_despawn = true
	collision_mask = 0


func _garrison_idle_goal_xz() -> Vector3:
	return garrison_home


func _ensure_cube_visual() -> void:
	var scene_visual := get_node_or_null("Visual") as Node3D
	if scene_visual != null:
		_visual = scene_visual
		# Imported drone GLBs face +Z; steering uses look_at (-Z toward target).
		scene_visual.rotation.y = PI
		return

	_cube = get_node_or_null("Cube") as MeshInstance3D
	if _cube == null:
		_cube = MeshInstance3D.new()
		_cube.name = "Cube"
		var box := BoxMesh.new()
		box.size = Vector3.ONE * CUBE_SIZE_M
		_cube.mesh = box
		add_child(_cube)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _cube_color
	mat.roughness = 0.55
	_cube.material_override = mat


func _ensure_box_hitbox() -> void:
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null:
		col = CollisionShape3D.new()
		col.name = "CollisionShape3D"
		add_child(col)
	var box := BoxShape3D.new()
	box.size = Vector3.ONE * body_size_m()
	col.shape = box
	col.position = Vector3.ZERO


func _physics_process(delta: float) -> void:
	if not _shield_velocity.is_zero_approx():
		velocity = Vector3.ZERO
		_advance_flight(_shield_motion(delta), delta, true)
		return
	if _target == null or not is_instance_valid(_target):
		queue_free()
		return
	if can_despawn_when_behind() and not never_despawn and not garrisoned and should_despawn_enemy(
		_target.global_position, _target_facing_xz(), global_position
	):
		queue_free()
		return

	_stun_left = maxf(_stun_left - delta, 0.0)
	_tick_air_targeting(delta)
	if _stun_left > 0.0:
		velocity = Vector3.ZERO
		_hit_velocity = Vector3.ZERO
		if _flight_field(global_position.x, _terrain):
			_recover_hull()
		elif collision_mask != 0:
			move_and_slide()
		_update_weapons(delta)
		return

	_update_fly_state()
	_steer(delta)
	velocity += _hit_velocity
	_hit_velocity = _hit_velocity.move_toward(
		Vector3.ZERO,
		HIT_KNOCKBACK_SPEED / maxf(HIT_KNOCKBACK_DECAY_SEC, 0.001) * delta
	)
	_move_flight(delta)
	if garrisoned:
		_face_target()
	else:
		_face_heading(delta)
	_update_weapons(delta)


func _move_flight(delta: float) -> void:
	_advance_flight(velocity * delta, delta)


func _advance_flight(motion: Vector3, delta: float, pushed := false) -> void:
	var start := global_position
	var finish := start + motion
	var field := _flight_field(finish.x, _terrain)
	if not field and finish.x != start.x:
		field = _flight_field(start.x, _terrain)
	if not field:
		if pushed:
			move_and_collide(motion)
		elif collision_mask == 0:
			global_position = finish
		else:
			move_and_slide()
		_snap_to_cruise_height(false, delta)
		return

	if not Clearance.flight_ready(_terrain, start, finish, HULL_RADIUS_M):
		_waiting_for_cliffs = true
		return
	if _waiting_for_cliffs:
		_waiting_for_cliffs = false
		if _recover_hull():
			return
	if finish == start:
		_snap_to_cruise_height(false, delta)
		return

	_ground_height = flight_ground_y(finish, _terrain)
	var goal := _cruise_target_y(_ground_height)
	finish.y = _follow_cliffs(finish, motion / maxf(delta, 0.0001), goal, delta)
	# A valid end height alone can still cut across the lip of a wall.
	# Hold the horizontal step and gain altitude until the whole hull fits.
	var climb := start + Vector3.UP * (CLIFF_CLIMB_MPS * delta)
	if finish.y > climb.y or not field.flight_clear(start, finish, HULL_RADIUS_M):
		if _recover_hull() or not field.flight_clear(start, climb, HULL_RADIUS_M):
			return
		finish = climb
	global_position = finish


func _recover_hull() -> bool:
	# A tile can return around an existing drone. Sweeps ignore initial
	# overlaps, so find the open sky again without drawing a path through rock.
	var top := flight_ground_y(global_position, _terrain)
	if global_position.y >= top + HULL_RADIUS_M:
		return false
	global_position.y = top + CRUISE_HEIGHT_M
	reset_physics_interpolation()
	return true


func _update_fly_state() -> void:
	var facing := _target_facing_xz()
	var in_front := AutoRifleScript.is_in_front(_target.global_position, facing, global_position)
	var dist := AutoRifleScript.xz_distance(global_position, _target.global_position)
	if not in_front:
		fly_state = FlyState.CATCH_UP
	elif dist > WEAPON_RANGE_M + 2.0:
		fly_state = FlyState.APPROACH
	else:
		fly_state = FlyState.KITE


func _steer(delta: float) -> void:
	if garrisoned:
		_steer_garrison(delta)
		return
	var desired := _desired_xz()
	var to := desired - Vector3(global_position.x, 0.0, global_position.z)
	to.y = 0.0
	if to.length_squared() < 0.04:
		velocity = Vector3(velocity.x, 0.0, velocity.z).lerp(Vector3.ZERO, minf(delta * 6.0, 1.0))
		velocity.y = 0.0
		return
	var dir := to.normalized()
	var speed := _get_move_speed()
	if fly_state == FlyState.KITE:
		speed = minf(speed, to.length() * 2.5)
	_steer_heading_toward(dir, FLIGHT_TURN_RATE_DEG, delta)
	_apply_flight_velocity(speed, delta)


func _steer_garrison(delta: float) -> void:
	tick_garrison_aggro(_target.global_position)
	var goal := _garrison_goal_xz()
	var to := goal - Vector3(global_position.x, 0.0, global_position.z)
	to.y = 0.0
	if to.length_squared() < 0.25:
		velocity = Vector3(velocity.x, 0.0, velocity.z).lerp(Vector3.ZERO, minf(delta * 6.0, 1.0))
		velocity.y = 0.0
		return
	velocity = to.normalized() * _get_move_speed()


func _desired_xz() -> Vector3:
	var player := _target.global_position
	var facing := _target_facing_xz()
	match fly_state:
		FlyState.CATCH_UP:
			return Vector3(player.x, 0.0, player.z) + facing * (KITE_HOLD_M * 0.5)
		FlyState.APPROACH:
			return Vector3(player.x, 0.0, player.z) + facing * KITE_HOLD_M
		_:
			return Vector3(player.x, 0.0, player.z) + facing * KITE_HOLD_M


func _steer_heading_toward(desired_dir: Vector3, turn_rate_deg: float, delta: float) -> void:
	var flat := Vector3(desired_dir.x, 0.0, desired_dir.z)
	if flat.length_squared() < 0.0001:
		return
	_flight_heading = rotate_heading_toward(_flight_heading, flat, turn_rate_deg, delta)


func _apply_flight_velocity(target_speed: float, delta: float) -> void:
	var current_speed := Vector3(velocity.x, 0.0, velocity.z).length()
	var new_speed := move_toward(
		current_speed,
		maxf(target_speed, 0.0),
		FLIGHT_SPEED_ACCEL_MPS2 * maxf(delta, 0.0)
	)
	if _flight_heading.length_squared() < 0.0001:
		velocity = Vector3.ZERO
		velocity.y = 0.0
		return
	velocity = _flight_heading * new_speed
	velocity.y = 0.0


func _face_heading(delta: float) -> void:
	if garrisoned and not _garrison_aggroed:
		_look_at_point(_shield_siege_aim())
		return
	if _flight_heading.length_squared() < 0.0001:
		return
	var forward := Vector3(_flight_heading.x, 0.0, _flight_heading.z).normalized()
	var target_basis := Basis.looking_at(forward, Vector3.UP).orthonormalized()
	global_transform.basis = global_transform.basis.slerp(
		target_basis,
		minf(FACE_SLERP_RATE * maxf(delta, 0.0), 1.0)
	)


func _init_flight_heading_from_transform() -> void:
	var forward := -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() > 0.0001:
		_flight_heading = forward.normalized()


static func rotate_heading_toward(
	current: Vector3,
	target: Vector3,
	max_turn_deg: float,
	delta: float
) -> Vector3:
	var cur := Vector3(current.x, 0.0, current.z)
	var tgt := Vector3(target.x, 0.0, target.z)
	if cur.length_squared() < 0.0001:
		cur = Vector3(-1.0, 0.0, 0.0)
	else:
		cur = cur.normalized()
	if tgt.length_squared() < 0.0001:
		return cur
	tgt = tgt.normalized()
	var max_rad := deg_to_rad(maxf(max_turn_deg, 0.0)) * maxf(delta, 0.0)
	var angle := cur.signed_angle_to(tgt, Vector3.UP)
	var turn := clampf(angle, -max_rad, max_rad)
	return cur.rotated(Vector3.UP, turn).normalized()


static func _flight_field(world_x: float, terrain: TerrainManager) -> Clearance:
	if not terrain:
		return null
	var field := terrain.formation_clearance_at(world_x)
	if field:
		return field
	# The hull can enter the next biome before its centre crosses the seam.
	var offset := fposmod(world_x, TerrainManager.CHUNK_SIZE)
	if offset <= HULL_RADIUS_M:
		return terrain.formation_clearance_at(world_x - HULL_RADIUS_M)
	if offset >= TerrainManager.CHUNK_SIZE - HULL_RADIUS_M:
		return terrain.formation_clearance_at(world_x + HULL_RADIUS_M)
	return null


static func spawn_site(world: Vector3, terrain: TerrainManager, target: Node3D) -> Vector3:
	var field := _flight_field(world.x, terrain)
	if not field:
		return world
	if not Clearance.flight_ready(terrain, world, world, HULL_RADIUS_M):
		return Vector3.INF
	# A hull overlap alone misses a spawn entirely inside a hollow mesh.
	# Descend from open sky first, then validate the final volume.
	world.y = flight_ground_y(world, terrain) + CRUISE_HEIGHT_M
	if is_instance_valid(target):
		world.y = maxf(world.y, target.global_position.y)
	return world if field.flight_clear(world, world, HULL_RADIUS_M) else Vector3.INF


static func flight_ground_y(world: Vector3, terrain: TerrainManager) -> float:
	if terrain == null:
		return 0.0
	world.y = terrain.sample_height(world.x, world.z)
	var cliffs := _flight_field(world.x, terrain)
	return cliffs.flight_surface(world, HULL_RADIUS_M) if cliffs else world.y


func _cruise_target_y(ground: float) -> float:
	var target_y := ground + CRUISE_HEIGHT_M
	if is_instance_valid(_target):
		target_y = maxf(target_y, _target.global_position.y)
	return target_y


func _snap_to_cruise_height(instant: bool, delta: float = 0.016) -> void:
	var p := global_position
	_ground_height = flight_ground_y(p, _terrain)
	var target_y := _cruise_target_y(_ground_height)
	if instant:
		_lead_xz = Vector2.INF
		_crest_height = -INF
		global_position.y = target_y
		return
	if _flight_field(p.x, _terrain):
		global_position.y = _follow_cliffs(p, Vector3.ZERO, target_y, delta)
	else:
		global_position.y = move_toward(p.y, target_y, HEIGHT_FOLLOW_RATE * delta)


func _follow_cliffs(p: Vector3, travel: Vector3, target_y: float, delta: float) -> float:
	# Refresh the prediction by distance, but check the hull itself every tick
	# so sharp turns and newly streamed ledges cannot leave us inside rock.
	if travel.length_squared() > 1.0:
		var ahead := p + travel * CLIFF_LOOKAHEAD_SEC
		var at := Vector2(ahead.x, ahead.z)
		if at.distance_squared_to(_lead_xz) >= CLIFF_PROBE_STEP_M * CLIFF_PROBE_STEP_M:
			_lead_xz = at
			var height := flight_ground_y(ahead, _terrain) + CRUISE_HEIGHT_M
			# A thin ridge can slip between the lead probe and the hull.
			# Hold its height until we pass it or turn away.
			var here := Vector2(p.x, p.z)
			var near := Geometry2D.get_closest_point_to_segment(_crest_xz, here, at)
			if height >= _crest_height or near.distance_squared_to(_crest_xz) > HULL_RADIUS_M * HULL_RADIUS_M:
				_crest_xz = at
				_crest_height = height
		target_y = maxf(target_y, _crest_height)
	var rise := target_y - global_position.y
	var rate := clampf(rise * 5.0 if rise > 0.0 else -rise * 1.5, HEIGHT_FOLLOW_RATE, CLIFF_CLIMB_MPS)
	var next_y := move_toward(global_position.y, target_y, rate * delta)
	return maxf(_ground_height + HULL_RADIUS_M + HULL_GAP_M, next_y)


func _face_target() -> void:
	if _target == null or not is_instance_valid(_target):
		return
	var look := _target.global_position
	if garrisoned and not _garrison_aggroed:
		look = _shield_siege_aim()
	_look_at_point(look)


func _shield_siege_aim() -> Vector3:
	var shield := garrison_shield()
	if shield != null and shield.has_method("aim_mid_from"):
		return shield.aim_mid_from(global_position)
	return Vector3(garrison_anchor.x, global_position.y + 25.0, garrison_anchor.z)


func _look_at_point(look: Vector3) -> void:
	var to := look - global_position
	if to.length_squared() < 0.0001:
		return
	if absf(to.normalized().dot(Vector3.UP)) > 0.98:
		to.y = 0.0
		if to.length_squared() < 0.0001:
			return
		look = global_position + to.normalized()
	look_at(look, Vector3.UP)


## Subclasses implement weapons. Base is a no-op.
func _update_weapons(_delta: float) -> void:
	pass


func can_despawn_when_behind() -> bool:
	return true


func can_fire_weapons() -> bool:
	if _target == null or not is_instance_valid(_target):
		return false
	if _stun_left > 0.0:
		return false
	if garrisoned and not _garrison_aggroed:
		return false
	return xz_distance_to_target() <= WEAPON_RANGE_M and _has_clear_aim()


## Flight clearance protects the hull, but a ridge can still separate it
## from the rider. Check both sides of a Badlands campaign boundary.
func _has_clear_aim() -> bool:
	if _waiting_for_cliffs or not is_instance_valid(_target):
		return false
	if not _terrain:
		return true
	var at := _target.global_position
	var source := _terrain.formation_clearance_at(global_position.x)
	var destination := _terrain.formation_clearance_at(at.x)
	if not source and not destination:
		return true
	if (source and not source.ready_at(global_position)) or (destination and not destination.ready_at(at)):
		return false
	if not _clear_segment(global_position, at):
		return false
	var muzzle := _weapon_origin(at)
	return muzzle == global_position or _clear_segment(muzzle, at)


func _clear_segment(origin: Vector3, at: Vector3) -> bool:
	# Jolt can miss the back of a one-sided cliff when a streamed mesh
	# encloses the shooter. Trace from the rider as well as from the drone.
	return WeaponTargeting.has_line_of_sight(at, self, origin) \
			and WeaponTargeting.has_line_of_sight(origin, _target, at)


func _weapon_origin(_at: Vector3) -> Vector3:
	return global_position


func uses_air_targeting() -> bool:
	return _airborne_time >= AIR_TARGETING_ENTER_SEC


func _tick_air_targeting(delta: float) -> void:
	if _is_target_gliding():
		_airborne_time += delta
		_grounded_time = 0.0
	else:
		_grounded_time += delta
		if _grounded_time >= AIR_TARGETING_EXIT_SEC:
			_airborne_time = 0.0


func _is_target_gliding() -> bool:
	if _target == null or not is_instance_valid(_target):
		return false
	if _target is GliderPlayer:
		return (_target as GliderPlayer).is_gliding()
	if _target.has_method("is_gliding"):
		return bool(_target.call("is_gliding"))
	return false


func xz_distance_to_target() -> float:
	if _target == null or not is_instance_valid(_target):
		return INF
	return AutoRifleScript.xz_distance(global_position, _target.global_position)


func get_hit_fragment_kit() -> PackedScene:
	return DRONE_FRAGMENT_KIT


func get_hit_fragment_count(
	is_crit: bool,
	weapon_family: StringName = &"",
	is_lethal: bool = false
) -> int:
	if is_lethal:
		return KILL_FRAGMENT_COUNT
	return super.get_hit_fragment_count(is_crit, weapon_family, false)


func get_hit_fragment_scale_mult(is_lethal: bool = false) -> float:
	var size_mult := (
		HULL_PLATE_SCALE if is_lethal else HIT_FRAGMENT_SCALE_MULT
	)
	return DRONE_SIZE_MULT * size_mult


func _try_spawn_hit_fragments(
	hit_dir: Vector3,
	is_crit: bool,
	weapon_family: StringName,
	is_lethal: bool = false
) -> void:
	if not is_lethal and _hit_fragment_cooldown_left > 0.0:
		return
	var kit := get_hit_fragment_kit()
	if kit == null:
		return
	var hit_pos := _hit_fragment_spawn_pos(hit_dir)
	var count := get_hit_fragment_count(is_crit, weapon_family, is_lethal)
	if count <= 0:
		return
	var spark_color := Color(1.6, 0.58, 0.12) if is_lethal else Color.TRANSPARENT
	EnemyHitFragmentVfxScript.spawn(
		get_tree(),
		kit,
		hit_pos,
		hit_dir,
		count,
		get_hit_fragment_scale_mult(is_lethal),
		_terrain,
		is_lethal,
		weapon_family,
		spark_color,
		is_lethal,
		_hit_fragment_priority(is_crit, is_lethal),
		_launch_wreckage if is_lethal else Callable()
	)
	_hit_fragment_cooldown_left = HIT_FRAGMENT_COOLDOWN_SEC


func _launch_wreckage(shard: RigidBody3D, hit_dir: Vector3) -> void:
	var rng := RunRandom.effects
	var index := shard.get_index()
	var arc: Vector3 = WRECKAGE_ARCS[index % WRECKAGE_ARCS.size()]
	var launch := (velocity * 0.32).limit_length(3.4)
	if hit_dir.is_zero_approx():
		# Damage with no incoming projectile still scatters around the hull.
		var angle := rotation.y + TAU * index / KILL_FRAGMENT_COUNT + rng.randf_range(-0.4, 0.4)
		launch += Vector3(cos(angle), 0.0, sin(angle)) * rng.randf_range(4.0, 7.5)
	else:
		var forward := hit_dir.normalized()
		var side := forward.cross(Vector3.UP).normalized()
		if side.is_zero_approx():
			side = Vector3.RIGHT
		launch += forward * rng.randf_range(6.5, 10.8)
		launch += side * arc.x * rng.randf_range(3.0, 5.2)
	launch.y = clampf(launch.y, -5.0, 4.2) + arc.y + rng.randf_range(-0.55, 0.55)
	shard.linear_velocity = launch
	# Control angular speed directly so a small hull's inertia can't turn
	# the same torque impulse into a blur.
	var axis := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
	shard.angular_velocity = axis.normalized() * (arc.z + rng.randf_range(-0.85, 0.85))
	shard.angular_damp = rng.randf_range(0.18, 0.52)


func _try_spawn_hit_sparks(
	hit_dir: Vector3,
	is_crit: bool,
	_weapon_family: StringName,
	is_lethal: bool
) -> void:
	if invulnerable:
		return
	if not is_lethal and _hit_fragment_cooldown_left > 0.0:
		return
	var count := HIT_SPARK_COUNT
	if is_lethal:
		count = HIT_SPARK_KILL_COUNT
	elif is_crit:
		count = HIT_SPARK_CRIT_COUNT
	var spark_color := _resolve_hit_spark_color()
	var glow := DroneHitSparkVfxScript.DEFAULT_GLOW_STRENGTH
	var spark_length := DroneHitSparkVfxScript.SPARK_LENGTH_M
	if is_lethal:
		# The first discharge retains the thruster colour. The metal cools to amber.
		glow = 3.0
		spark_length *= 2.2
	DroneHitSparkVfxScript.spawn(
		get_tree(),
		_hit_fragment_spawn_pos(hit_dir),
		hit_dir,
		spark_color,
		count,
		glow,
		spark_length
	)
	_hit_fragment_cooldown_left = HIT_FRAGMENT_COOLDOWN_SEC


func _resolve_hit_spark_color() -> Color:
	if _visual != null:
		var streak_vfx := _visual.get_node_or_null("Body") as DroneStreakVfxScript
		if streak_vfx != null:
			return streak_vfx.get_spark_color()
	return HIT_SPARK_FALLBACK_COLOR


func _resolve_damage_spark_color() -> Color:
	var base := _resolve_hit_spark_color()
	return Color(
		maxf(base.r, 2.0),
		minf(base.g, 0.45),
		minf(base.b, 0.12),
		base.a
	)


func _ensure_damage_sparks() -> void:
	if _damage_sparks != null or _visual == null:
		return
	_damage_sparks = DroneDamageSparkVfxScript.attach(
		_visual,
		_resolve_damage_spark_color()
	)


func _clear_damage_sparks() -> void:
	if _damage_sparks == null:
		return
	if is_instance_valid(_damage_sparks):
		_damage_sparks.queue_free()
	_damage_sparks = null


func take_damage(
	amount: int,
	hit_dir: Vector3 = Vector3.ZERO,
	is_crit: bool = false,
	knockback_speed: float = HIT_KNOCKBACK_SPEED,
	weapon_family: StringName = &""
) -> bool:
	if invulnerable:
		return false
	var previous_hp := _hp
	var died := super.take_damage(amount, hit_dir, is_crit, knockback_speed, weapon_family)
	if not died and _hp < previous_hp:
		EnemyAudio.play(self, &"drone_hit", global_position)
	if not died and _hp < _max_health:
		_ensure_damage_sparks()
	return died


func _die(from_pos: Vector3, weapon_family: StringName = &"") -> void:
	EnemyAudio.play(self, &"drone_death", global_position)
	var hit_dir := global_position - from_pos
	_try_spawn_hit_fragments(hit_dir, false, weapon_family, true)
	# A homing rocket already supplies its own fireball, pressure wave and camera kick.
	if weapon_family != UpgradeCatalog.FAMILY_ROCKET:
		AerialExplosionVfx.spawn(get_tree(), global_position, DESTRUCTION, 1.0, _terrain, hit_dir, self)
		RocketBlast.spawn(SceneUtil.world_parent(get_tree()), global_position, RocketBlast.Kind.DRONE_DEATH)
	_clear_damage_sparks()
	set_physics_process(false)
	var collision := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collision != null:
		collision.disabled = true
	if _visual != null:
		var streak_vfx := _visual.get_node_or_null("Body") as DroneStreakVfx
		if streak_vfx != null:
			streak_vfx.prepare_for_death()
		_visual.visible = false
	elif _cube != null:
		_cube.visible = false
	died.emit()
	queue_free()


func _apply_visual_scale() -> void:
	if _visual != null:
		_visual.scale = Vector3.ONE * DRONE_SIZE_MULT
		return
	if _cube != null and _cube.mesh is BoxMesh:
		(_cube.mesh as BoxMesh).size = Vector3.ONE * body_size_m()


func get_type_flare() -> Node3D:
	if _visual == null:
		return null
	var flare := _visual.find_child("TypeFlare", true, false)
	if flare != null and flare.get_script() == DroneTypeFlareScript:
		return flare
	return null


func _apply_hitbox_scale() -> void:
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col == null or col.shape == null:
		return
	if col.shape is BoxShape3D:
		(col.shape as BoxShape3D).size = Vector3.ONE * body_size_m()


func _sync_anim_speed() -> void:
	pass


func _update_contact(_delta: float) -> void:
	pass


func _is_spawn_active() -> bool:
	return false


static func drone_cap_for_level(level: int) -> int:
	if level < DRONE_MIN_LEVEL:
		return 0
	return level - DRONE_MIN_LEVEL + 1


static func move_speed_for_drone_level(level: int) -> float:
	if level < DRONE_MIN_LEVEL:
		return BASE_MOVE_SPEED_MPS
	return BASE_MOVE_SPEED_MPS + float(level - DRONE_MIN_LEVEL)


static func spawn_ahead_m() -> float:
	return SPAWN_AHEAD_M


static func body_size_m() -> float:
	return CUBE_SIZE_M * DRONE_SIZE_MULT
