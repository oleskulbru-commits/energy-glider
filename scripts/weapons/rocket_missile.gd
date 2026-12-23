class_name RocketMissile
extends Area3D

## Lofted homing missile with drone mesh visual and sand-texture smoke trail.

const AutoRocketScript := preload("res://scripts/weapons/auto_rocket.gd")
const SwarmPillScript := preload("res://scripts/enemies/swarm_pill.gd")
const DroneMissileProjectileScene := preload("res://scenes/enemies/rebel_drones/drone_missile_projectile.tscn")
const SandParticleVfxScript := preload("res://scripts/vfx/sand_particle_vfx.gd")
const AerialExplosionVfxScript := preload("res://scripts/vfx/aerial_explosion_vfx.gd")

const SPEED_MPS := 35.0
const LIFETIME_SEC := 8.0
const MAX_RETARGETS := 4
const STRAIGHT_FLIGHT_SEC := 2.0
const LOFT_M := 6.0
const BOOST_SEC := LOFT_M / SPEED_MPS
const HOMING := 0.85
const DAMAGE := 28
const KNOCKBACK_SPEED := 20.0
const AIM_UP_M := 0.7

const STREAK_COLOR := Color(1.0, 0.55, 0.15, 0.85)
const STREAK_GLOW := 3.2


var _target: Node3D
var _dir := Vector3.UP
## XZ facing at fire time — used for retarget (loft `_dir` is UP and has no XZ).
var _launch_facing := Vector3(-1.0, 0.0, 0.0)
var _life := LIFETIME_SEC
var _boost_left := BOOST_SEC
var _spent := false
var _retarget_count := 0
var _straight_flight := false
var _damage := DAMAGE
var _speed := SPEED_MPS
var _crit_chance := 0.0
var _knockback_speed := KNOCKBACK_SPEED
var _rng := RandomNumberGenerator.new()
var _smoke_trail: GPUParticles3D


func append_reticle_targets(targets: Array[Node3D]) -> void:
	if is_instance_valid(_target):
		targets.append(_target)


func _ready() -> void:
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)
	_smoke_trail = get_node_or_null("SmokeTrail") as GPUParticles3D
	_setup_visual()
	_setup_trail()


func launch(
	origin: Vector3,
	target: Node3D,
	amount: int = DAMAGE,
	speed_mps: float = SPEED_MPS,
	crit_chance: float = 0.0,
	knockback_speed: float = KNOCKBACK_SPEED,
	facing_xz: Vector3 = Vector3.ZERO
) -> void:
	global_position = origin
	_target = target
	add_to_group(WeaponTargeting.RETICLE_SOURCES)
	_damage = maxi(amount, 1)
	_speed = maxf(speed_mps, 0.01)
	_crit_chance = clampf(crit_chance, 0.0, UpgradeCatalog.CRIT_CAP)
	_knockback_speed = maxf(knockback_speed, 0.0)
	_spent = false
	_life = LIFETIME_SEC
	_boost_left = BOOST_SEC
	_retarget_count = 0
	_straight_flight = false
	_dir = Vector3.UP
	_launch_facing = _resolve_launch_facing(origin, target, facing_xz)
	_rng.randomize()
	_orient()
	if _smoke_trail != null:
		_smoke_trail.emitting = true


func _setup_visual() -> void:
	if get_node_or_null("ProjectileVisual") != null:
		return
	var visual_root := Node3D.new()
	visual_root.name = "ProjectileVisual"
	visual_root.basis = Basis.from_euler(Vector3(0.0, PI, 0.0))
	add_child(visual_root)
	move_child(visual_root, 0)
	var projectile: Node3D = DroneMissileProjectileScene.instantiate()
	visual_root.add_child(projectile)
	_tint_streak_orange(visual_root)


func _setup_trail() -> void:
	if _smoke_trail == null:
		return
	SandParticleVfxScript.configure_gpu_missile_trail(
		_smoke_trail,
		SandParticleVfxScript.material_for_rocket_trail(),
		SandParticleVfxScript.ROCKET_TRAIL_COLOR
	)
	_smoke_trail.emitting = false


func _tint_streak_orange(root: Node) -> void:
	var streak := root.find_child("Streak", true, false) as MeshInstance3D
	if streak == null:
		return
	var mat := streak.material_override
	if mat is ShaderMaterial:
		var shader_mat := (mat as ShaderMaterial).duplicate()
		shader_mat.set_shader_parameter(
			"ColorParameter",
			Color(STREAK_COLOR.r * 1.6, STREAK_COLOR.g * 1.4, STREAK_COLOR.b * 1.6, STREAK_COLOR.a)
		)
		shader_mat.set_shader_parameter("GlowStrength", STREAK_GLOW)
		streak.material_override = shader_mat
	elif mat is StandardMaterial3D:
		var std_mat := (mat as StandardMaterial3D).duplicate()
		std_mat.albedo_color = Color(STREAK_COLOR.r, STREAK_COLOR.g, STREAK_COLOR.b, 0.65)
		std_mat.emission = Color(STREAK_COLOR.r, STREAK_COLOR.g * 0.7, STREAK_COLOR.b * 0.4, 1.0)
		streak.material_override = std_mat


func _resolve_launch_facing(origin: Vector3, target: Node3D, facing_xz: Vector3) -> Vector3:
	var facing := Vector3(facing_xz.x, 0.0, facing_xz.z)
	if facing.length_squared() > 0.0001:
		return facing.normalized()
	if target != null and is_instance_valid(target):
		var to := Vector3(target.global_position.x - origin.x, 0.0, target.global_position.z - origin.z)
		if to.length_squared() > 0.0001:
			return to.normalized()
	return Vector3(-1.0, 0.0, 0.0)


func _physics_process(delta: float) -> void:
	if _spent:
		return
	_boost_left = maxf(_boost_left - delta, 0.0)
	if _boost_left > 0.0:
		_dir = Vector3.UP
	else:
		var aim := _aim_vector()
		if aim.length_squared() > 0.0001:
			_dir = _dir.lerp(aim.normalized(), HOMING).normalized()
	global_position += _dir * _speed * delta
	_orient()
	_life -= delta
	if _life <= 0.0:
		queue_free()


func _aim_vector() -> Vector3:
	if _straight_flight:
		return Vector3.ZERO
	if not _is_lock_alive():
		_retarget()
	if _straight_flight or _target == null or not is_instance_valid(_target):
		_target = null
		return Vector3.ZERO
	return WeaponTargeting.lock_point(_target, global_position) - global_position


func _is_lock_alive() -> bool:
	if _target == null or not is_instance_valid(_target):
		return false
	if _target is SwarmPillScript:
		return (_target as SwarmPillScript).is_alive()
	return true


func _retarget() -> void:
	if _straight_flight:
		_target = null
		return
	if _retarget_count >= MAX_RETARGETS:
		_begin_straight_flight()
		return
	_target = null
	var tree := get_tree()
	if tree == null or tree.get_node_count_in_group(&"swarm_pill") == 0:
		return
	_target = AutoRocketScript.pick_best_target(
		tree.get_nodes_in_group("swarm_pill"),
		global_position,
		_retarget_facing(),
		AutoRocketScript.RANGE_M
	)
	if _target != null:
		_retarget_count += 1


func _begin_straight_flight() -> void:
	_straight_flight = true
	_target = null
	_life = minf(_life, STRAIGHT_FLIGHT_SEC)


func _retarget_facing() -> Vector3:
	var launch := Vector3(_launch_facing.x, 0.0, _launch_facing.z)
	if launch.length_squared() > 0.0001:
		return launch.normalized()
	var motion := Vector3(_dir.x, 0.0, _dir.z)
	if motion.length_squared() > 0.0001:
		return motion.normalized()
	return Vector3(-1.0, 0.0, 0.0)


## Test/helper: clear a dead lock and pick a new living candidate.
func retarget_if_needed() -> Node3D:
	if _straight_flight:
		_target = null
		return null
	if not _is_lock_alive():
		_retarget()
	return _target


func _orient() -> void:
	if _dir.length_squared() < 0.0001:
		return
	if absf(_dir.dot(Vector3.UP)) > 0.98:
		look_at(global_position + _dir, Vector3.FORWARD)
	else:
		look_at(global_position + _dir, Vector3.UP)


func _on_body_entered(body: Node) -> void:
	if _spent:
		return
	var pill := body as SwarmPillScript
	if pill == null or not pill.is_alive():
		return
	var hit := _resolve_hit()
	pill.take_damage(hit.damage, _dir, hit.is_crit, _knockback_speed, UpgradeCatalog.FAMILY_ROCKET)
	_spent = true
	AerialExplosionVfxScript.spawn(get_tree(), global_position, null, 1.0, null, _dir, pill)
	if _smoke_trail != null:
		_smoke_trail.emitting = false
	queue_free()


func _resolve_hit() -> Dictionary:
	var is_crit := AutoRifle.roll_crit(_crit_chance, _rng)
	return {
		"is_crit": is_crit,
		"damage": AutoRifle.crit_damage_for(_damage, is_crit)
	}
