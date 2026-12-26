class_name RocketMissile
extends Area3D

## Lofted homing missile with an independent, wind-driven exhaust trail.

signal detonated(point: Vector3, critical: bool)

const AutoRocketScript := preload("res://scripts/weapons/auto_rocket.gd")
const SwarmPillScript := preload("res://scripts/enemies/swarm_pill.gd")
const DroneMissileProjectileScene := preload("res://scenes/enemies/rebel_drones/drone_missile_projectile.tscn")
const Trail := preload("res://scripts/vfx/rocket_trail.gd")
const Blast := preload("res://scripts/vfx/rocket_blast.gd")
const MOTOR_SHADER := preload("res://shaders/rocket_motor.gdshader")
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

# Centre of the exhaust port after rotating the drone mesh to face forward.
const NOZZLE_OFFSET := Vector3(-0.016, 0.089, 0.315)
static var _motor_mesh: QuadMesh

var launch_side := 1.0
var targeting: WeaponTargeting
var aimed_at_launch := false
var _visual := Node3D.new()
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
var _trail: Trail
var _motor: MeshInstance3D


func append_reticle_targets(targets: Array[Node3D]) -> void:
	if is_instance_valid(_target):
		targets.append(_target)


func _ready() -> void:
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)
	_setup_visual()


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
	WeaponTargeting.watch_shot(target, self)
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
	var nozzle := _motor.global_position
	_trail = Trail.start(get_parent(), nozzle)
	Blast.spawn(get_parent(), nozzle, Blast.Kind.LAUNCH)
	_motor.set_instance_shader_parameter(&"boost", 1.0)


func _setup_visual() -> void:
	add_child(_visual)
	var projectile := DroneMissileProjectileScene.instantiate() as Node3D
	projectile.name = "ProjectileVisual"
	projectile.rotation.y = PI
	# Replace only this copy's blue drone streak and light.
	var streak := projectile.find_child("Streak", true, false)
	if streak:
		streak.free()
	_visual.add_child(projectile)
	if not _motor_mesh:
		var mat := ShaderMaterial.new()
		mat.shader = MOTOR_SHADER
		mat.render_priority = -5
		_motor_mesh = QuadMesh.new()
		_motor_mesh.material = mat
	_motor = MeshInstance3D.new()
	_motor.mesh = _motor_mesh
	_motor.position = NOZZLE_OFFSET
	_motor.extra_cull_margin = 2.7
	_motor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visual.add_child(_motor)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.53, 0.16)
	light.light_energy = 2.2
	light.omni_range = 2.7
	_motor.add_child(light)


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
	_life -= delta
	_orient()
	_motor.set_instance_shader_parameter(&"boost", _boost_left / BOOST_SEC)
	if is_instance_valid(_trail):
		_trail.trace_to(_motor.global_position)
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
	if targeting != null:
		var scan := targeting.new_scan(tree, global_position, _retarget_facing())
		_target = scan.pick(UpgradeCatalog.FAMILY_ROCKET, AutoRocketScript.RANGE_M, aimed_at_launch)
	else:
		_target = AutoRocketScript.pick_best_target(
			tree.get_nodes_in_group("swarm_pill"),
			global_position,
			_retarget_facing(),
			AutoRocketScript.RANGE_M
		)
	if _target != null:
		_retarget_count += 1
	WeaponTargeting.watch_shot(_target, self)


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
	# Clear the rider and sail on alternating sides, then converge onto
	# the original homing path. The collision body stays on that path.
	var age := LIFETIME_SEC - _life
	var spread := 0.74 + 0.58 * smoothstep(0.0, BOOST_SEC, age)
	var offset := spread * (1.0 - smoothstep(BOOST_SEC, 0.33, age))
	_visual.global_position = global_position + _launch_facing.cross(Vector3.UP) * launch_side * offset


func _on_body_entered(body: Node) -> void:
	if _spent:
		return
	var pill := body as SwarmPillScript
	if pill == null or not pill.is_alive():
		return
	var hit := _resolve_hit()
	pill.take_damage(hit.damage, _dir, hit.is_crit, _knockback_speed, UpgradeCatalog.FAMILY_ROCKET)
	_spent = true
	detonated.emit(global_position, hit.is_crit)
	AerialExplosionVfxScript.spawn(get_tree(), global_position, Blast.explosion_preset(), 1.0, null, _dir, pill)
	Blast.spawn(get_parent(), global_position, Blast.Kind.IMPACT, hit.is_crit)
	queue_free()


func _resolve_hit() -> Dictionary:
	var is_crit := AutoRifle.roll_crit(_crit_chance, _rng)
	return {
		"is_crit": is_crit,
		"damage": AutoRifle.crit_damage_for(_damage, is_crit)
	}
