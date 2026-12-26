class_name LaserBeam
extends Node3D

## Continuous cutting beam. Its damage clock keeps running while searching for a lock.

signal impacted(point: Vector3, critical: bool, hop: int)

const SwarmPillScript := preload("res://scripts/enemies/swarm_pill.gd")

const Contact := preload("res://scripts/vfx/laser_contact.gd")
const VfxIntensity := preload("res://scripts/vfx/vfx_intensity.gd")
const BEAM_GLOW_WIDTH := 0.72
const BEAM_CORE_WIDTH := 0.10
const BEAM_TILE_LENGTH_M := 2.5

const _GLOW_MAT := preload("res://assets/materials/vfx/laser_beam_glow.tres")
const _CORE_MAT := preload("res://assets/materials/vfx/laser_beam_core.tres")

static var _unit_quad := QuadMesh.new()
static var _spark_mesh: BoxMesh
static var _spark_fade: Gradient

var _emitter: Contact
var _surge := 0.0

var finished := false
var emitter_socket: Node3D

var _fire_left := 0.0
var _next_tick := 0.0
var _target: Node3D
var _glow_ribbon: _BeamRibbon
var _core_ribbon: _BeamRibbon
var _spray: CPUParticles3D
var _burst: CPUParticles3D
var _bounce_count := 0
var _bounce_range := 0.0
var _acquire_range := 0.0
var _muzzle := Vector3.ZERO
var _hops: Array[Node3D] = []
var _hop_glow_ribbons: Array[_BeamRibbon] = []
var _hop_core_ribbons: Array[_BeamRibbon] = []


func has_contact() -> bool:
	return not finished and is_instance_valid(_target)


func append_reticle_targets(targets: Array[Node3D]) -> void:
	if has_contact():
		targets.append(_target)


func begin(
	fire_time: float,
	target: Node3D,
	damage_bonus: float,
	crit_chance: float,
	rng: RandomNumberGenerator,
	bounce_count: int = 0,
	bounce_range: float = 0.0,
	pills: Array = [],
	acquire_range: float = 0.0,
	origin := Vector3.ZERO
) -> void:
	_muzzle = origin
	_fire_left = maxf(fire_time, 0.0)
	_next_tick = AutoLaser.TICK_SEC
	_target = target
	add_to_group(WeaponTargeting.RETICLE_SOURCES)
	WeaponTargeting.watch_shot(target, self)
	_bounce_count = maxi(bounce_count, 0)
	_bounce_range = maxf(bounce_range, 0.0)
	_acquire_range = maxf(acquire_range, 0.0)
	finished = false
	_ensure_visuals()
	_rebuild_hops(pills, rng)
	if _is_target_alive():
		_surge = 1.0
		_show_beam(origin, _aim_point())
		_show_hops()
	_deal_tick(damage_bonus, crit_chance, rng)


func advance(
	delta: float,
	origin: Vector3,
	facing: Vector3,
	pills: Array,
	rng: RandomNumberGenerator,
	damage_bonus: float,
	crit_chance: float,
	acquire_range: float = -1.0,
	scan: AutoLaser.LockScan = null
) -> void:
	if acquire_range >= 0.0:
		_acquire_range = acquire_range
	_muzzle = origin
	if finished:
		return
	_surge = maxf(0.0, _surge - delta * 9.0)
	_fire_left -= delta
	if _fire_left <= 0.0:
		_finish()
		return
	if scan == null:
		scan = AutoLaser.LockScan.new()
	_follow_active_targets(origin, facing, pills, rng, scan)
	if _is_target_alive():
		_next_tick -= delta
		if _next_tick <= 0.0:
			_surge = 1.0
		_show_beam(origin, _aim_point())
		_show_hops()
		while _next_tick <= 0.0 and not finished:
			_deal_tick(damage_bonus, crit_chance, rng)
			scan.invalidate()
			_next_tick += AutoLaser.TICK_SEC
	else:
		_hide_beam()
		_next_tick -= delta
		while _next_tick <= 0.0 and not finished:
			_next_tick += AutoLaser.TICK_SEC


func _deal_tick(
	damage_bonus: float = 0.0,
	crit_chance: float = 0.0,
	rng: RandomNumberGenerator = null
) -> void:
	_hurt_living(_target, damage_bonus, crit_chance, rng, true, 0)
	_drop_dead_hops()
	for i in _hops.size():
		_hurt_living(_hops[i], damage_bonus, crit_chance, rng, false, i + 1)


## Reserve the other beams’ primaries when spreading a volley.
func _follow_active_targets(
	origin: Vector3, facing: Vector3, pills: Array, rng: RandomNumberGenerator, scan: AutoLaser.LockScan
) -> void:
	# An enemy can be freed between ticks. Aimed beams skip the owner's lock checks.
	var current := _target if _is_living(_target) else null
	var owner := get_parent() as AutoLaser
	var exclude: Dictionary = {}
	if owner != null and scan.spread:
		exclude = owner._claimed_lock_ids(self)
	elif owner != null and not owner.is_weapon_aiming():
		exclude = owner._claimed_lock_ids()
		if current != null:
			exclude.erase(current.get_instance_id())
	var next := scan.closest(pills, origin, facing, _acquire_range, exclude, current)
	if next == _target:
		return
	_target = next
	WeaponTargeting.watch_shot(next, self)
	_rebuild_hops(pills, rng)


func _is_target_alive() -> bool:
	if _target == null or not is_instance_valid(_target):
		_target = null
		return false
	if _target is SwarmPill and not (_target as SwarmPill).is_alive():
		_target = null
		return false
	return true


func _aim_point() -> Vector3:
	return WeaponTargeting.lock_point(_target, _muzzle)


func _finish() -> void:
	finished = true
	# Only the final hot contacts linger. The beam and its sand light stop now.
	for strip in [_glow_ribbon] + _hop_glow_ribbons:
		if strip != null and strip.contact.visible:
			var spot: Contact = strip.contact
			spot.reparent(SceneUtil.world_parent(get_tree()))
			spot.cool()
	hide()
	queue_free()


func _ensure_visuals() -> void:
	if _glow_ribbon != null:
		return
	_glow_ribbon = _make_beam_ribbon(BEAM_GLOW_WIDTH, _GLOW_MAT)
	_core_ribbon = _make_beam_ribbon(BEAM_CORE_WIDTH, _CORE_MAT)
	add_child(_glow_ribbon.mesh_instance)
	add_child(_core_ribbon.mesh_instance)
	_attach_light(_glow_ribbon, 0)
	_emitter = Contact.new()
	add_child(_emitter)
	_emitter.set_instance_shader_parameter(&"emitter", true)
	_spray = _make_sparks(false)
	_burst = _make_sparks(true)
	add_child(_spray)
	add_child(_burst)


func _make_beam_ribbon(width: float, mat_template: ShaderMaterial) -> _BeamRibbon:
	var ribbon := _BeamRibbon.new()
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = _unit_quad
	var mat := mat_template.duplicate() as ShaderMaterial
	mesh_instance.material_override = mat
	mesh_instance.set_instance_shader_parameter(&"is_core", mat_template == _CORE_MAT)
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_instance.visible = false
	mesh_instance.top_level = true
	ribbon.mesh_instance = mesh_instance
	ribbon.width = width
	ribbon.mat = mat
	return ribbon


func _attach_light(strip: _BeamRibbon, hop: int) -> void:
	var power := maxf(0.28, pow(AutoLaser.BOUNCE_DAMAGE_KEEP, hop))
	strip.mesh_instance.set_instance_shader_parameter(&"power", power)
	strip.mesh_instance.add_to_group(&"laser_primary_light" if hop == 0 else &"laser_bounce_light")
	strip.contact = Contact.new()
	add_child(strip.contact)
	strip.contact.set_instance_shader_parameter(&"power", power)


func _make_sparks(one_shot: bool) -> CPUParticles3D:
	if _spark_mesh == null:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.albedo_color = Color(4.0, 3.2, 2.0)
		_spark_mesh = BoxMesh.new()
		_spark_mesh.size = Vector3(0.021, 0.185, 0.021)
		_spark_mesh.material = mat
		_spark_fade = Gradient.new()
		_spark_fade.offsets = PackedFloat32Array([0.0, 0.25, 0.74, 1.0])
		_spark_fade.colors = PackedColorArray([
			Color(1, 0.92, 0.64), Color(1, 0.49, 0.11),
			Color(0.52, 0.095, 0.008), Color(0.08, 0.02, 0.0)
		])
	var sparks := CPUParticles3D.new()
	sparks.emitting = false
	sparks.one_shot = one_shot
	# Keep the individual strikes distinct from continuous cutting sparks.
	var gain := VfxIntensity.IMPACT if one_shot else VfxIntensity.RESIDUAL
	sparks.color = Color(gain, gain, gain, 1.0)
	sparks.explosiveness = 1.0 if one_shot else 0.15
	sparks.amount = 13 if one_shot else 9
	sparks.lifetime = 0.21 if one_shot else 0.26
	sparks.randomness = 0.65
	sparks.direction = Vector3(0.0, 1.0, 0.0)
	sparks.spread = 58.0
	sparks.particle_flag_align_y = true
	sparks.gravity = Vector3(0.0, -30.0, 0.0)
	sparks.initial_velocity_min = 5.0 if one_shot else 3.5
	sparks.initial_velocity_max = 10.0 if one_shot else 6.0
	sparks.scale_amount_min = 0.7
	sparks.scale_amount_max = 1.15
	sparks.color_ramp = _spark_fade
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.local_coords = false
	sparks.top_level = true
	sparks.mesh = _spark_mesh
	return sparks


func _show_beam(from: Vector3, to: Vector3) -> void:
	_ensure_visuals()
	visible = true
	global_position = from
	# Keep targeting and range on the gameplay muzzle. The visual tracks the mast.
	if is_instance_valid(emitter_socket):
		from = emitter_socket.global_position
	var length := from.distance_to(to)
	if length < 0.08:
		_hide_beam()
		visible = true
		return
	if not _emitter.visible:
		_emitter.flash(0.105)
		_emitter.show()
	_emitter.global_position = from
	_place_ribbons(_glow_ribbon, _core_ribbon, from, to, length)
	_place_sparks(to)
	if _spray != null:
		_spray.emitting = true


func _beam_basis(from: Vector3, to: Vector3) -> Basis:
	var beam_dir := (to - from).normalized()
	var mid := from.lerp(to, 0.5)
	var to_cam := Vector3.UP
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var raw := cam.global_position - mid
		if raw.length_squared() > 0.0001:
			to_cam = raw.normalized()
	var side := beam_dir.cross(to_cam)
	if side.length_squared() < 0.0001:
		side = beam_dir.cross(Vector3.UP)
	if side.length_squared() < 0.0001:
		side = beam_dir.cross(Vector3.RIGHT)
	side = side.normalized()
	var normal := side.cross(beam_dir).normalized()
	return Basis(side, beam_dir, normal)


func _place_ribbons(glow: _BeamRibbon, core: _BeamRibbon, from: Vector3, to: Vector3, length: float) -> void:
	# Change transforms only. Resizing each procedural mesh every tick rebuilds
	# and uploads its vertices for both layers of every bouncing beam.
	var pose := Transform3D(_beam_basis(from, to), from.lerp(to, 0.5))
	var tiles := maxf(length / BEAM_TILE_LENGTH_M, 1.0)
	glow.place(pose, length, tiles)
	core.place(pose, length, tiles)
	glow.mesh_instance.set_instance_shader_parameter(&"pulse", _surge)
	core.mesh_instance.set_instance_shader_parameter(&"pulse", _surge)
	glow.contact.global_position = to
	glow.contact.show()


func _place_sparks(at: Vector3) -> void:
	var outward := (_muzzle - at).slide(Vector3.UP).normalized()
	var ejection := (outward + Vector3.UP * 0.82).normalized()
	if _spray != null:
		_spray.direction = ejection
		_spray.global_position = at
	if _burst != null:
		_burst.direction = ejection
		_burst.global_position = at


func _pop_burst_at(at: Vector3) -> void:
	_ensure_visuals()
	if _burst == null:
		return
	_burst.global_position = at
	_burst.restart()
	_burst.emitting = true


func _hide_beam() -> void:
	if _glow_ribbon != null:
		_glow_ribbon.mesh_instance.visible = false
		_glow_ribbon.contact.hide()
		_emitter.hide()
	if _core_ribbon != null:
		_core_ribbon.mesh_instance.visible = false
	if _spray != null:
		_spray.emitting = false
	_hide_hops()


func _hurt_living(
	node: Variant,
	damage_bonus: float,
	crit_chance: float,
	rng: RandomNumberGenerator,
	pop_burst: bool,
	hop_index: int = 0
) -> void:
	if not _is_living(node):
		return
	_hurt_pill(node as SwarmPillScript, damage_bonus, crit_chance, rng, pop_burst, hop_index)


func _hurt_pill(
	pill: SwarmPillScript,
	damage_bonus: float,
	crit_chance: float,
	rng: RandomNumberGenerator,
	pop_burst: bool,
	hop_index: int = 0
) -> void:
	if pill == null:
		return
	var is_crit := AutoRifle.roll_crit(crit_chance, rng)
	var base := AutoLaser.bounce_tick_damage(AutoLaser.damage_for(damage_bonus), hop_index)
	var amount := AutoRifle.crit_damage_for(base, is_crit)
	var strip := _glow_ribbon if hop_index == 0 else _hop_glow_ribbons[hop_index - 1]
	var at := strip.contact.global_position if strip.contact.visible else WeaponTargeting.lock_point(pill, _muzzle)
	pill.take_damage(
		amount,
		Vector3.ZERO,
		is_crit,
		SwarmPillScript.HIT_KNOCKBACK_SPEED,
		UpgradeCatalog.FAMILY_LASER
	)
	impacted.emit(at, is_crit, hop_index)
	strip.contact.flash(0.17 if is_crit else 0.12, is_crit)
	if pop_burst:
		_pop_burst_at(at)


func _is_living(node: Variant) -> bool:
	## Untyped on purpose: a typed Node3D arg crashes if the hop was already freed.
	if node == null or not is_instance_valid(node):
		return false
	if not (node is Node3D):
		return false
	if node is SwarmPill and not (node as SwarmPill).is_alive():
		return false
	return true


func _rebuild_hops(pills: Array, rng: RandomNumberGenerator) -> void:
	_hops.clear()
	if _is_living(_target) and _bounce_count > 0:
		_hops = AutoRifle.build_bounce_chain(_target, pills, _bounce_count, _bounce_range, rng)
	_ensure_hop_visuals(_hops.size())
	_hide_hops()


func _ensure_hop_visuals(count: int) -> void:
	while _hop_glow_ribbons.size() < count:
		var hop := _hop_glow_ribbons.size() + 1
		var width := maxf(0.47, pow(0.79, hop))
		var glow_ribbon := _make_beam_ribbon(BEAM_GLOW_WIDTH * width, _GLOW_MAT)
		var core_ribbon := _make_beam_ribbon(BEAM_CORE_WIDTH * width, _CORE_MAT)
		add_child(glow_ribbon.mesh_instance)
		add_child(core_ribbon.mesh_instance)
		_attach_light(glow_ribbon, hop)
		core_ribbon.mesh_instance.set_instance_shader_parameter(
			&"power", maxf(0.28, pow(AutoLaser.BOUNCE_DAMAGE_KEEP, hop))
		)
		_hop_glow_ribbons.append(glow_ribbon)
		_hop_core_ribbons.append(core_ribbon)


func _drop_dead_hops() -> void:
	var keep: Array[Node3D] = []
	for hop in _hops:
		if _is_living(hop):
			keep.append(hop)
	_hops = keep


func _show_hops() -> void:
	_drop_dead_hops()
	if not _is_living(_target):
		_hide_hops()
		return
	var from := _aim_point()
	var prev_alive := true
	for i in _hops.size():
		var hop := _hops[i]
		var hop_alive := _is_living(hop)
		if i >= _hop_glow_ribbons.size() or not prev_alive or not hop_alive:
			if i < _hop_glow_ribbons.size():
				_hide_hop_segment(i)
			prev_alive = hop_alive
			if hop_alive:
				from = WeaponTargeting.lock_point(hop, from)
			continue
		var to := WeaponTargeting.lock_point(hop, from)
		_place_hop_segment(i, from, to)
		from = to
		prev_alive = true
	for i in range(_hops.size(), _hop_glow_ribbons.size()):
		_hide_hop_segment(i)


func _place_hop_segment(index: int, from: Vector3, to: Vector3) -> void:
	var length := from.distance_to(to)
	if length < 0.08:
		_hide_hop_segment(index)
		return
	_place_ribbons(_hop_glow_ribbons[index], _hop_core_ribbons[index], from, to, length)


func _hide_hop_segment(index: int) -> void:
	if index < _hop_glow_ribbons.size():
		_hop_glow_ribbons[index].mesh_instance.visible = false
		_hop_glow_ribbons[index].contact.hide()
	if index < _hop_core_ribbons.size():
		_hop_core_ribbons[index].mesh_instance.visible = false


func _hide_hops() -> void:
	for i in _hop_glow_ribbons.size():
		_hide_hop_segment(i)


class _BeamRibbon:
	var mesh_instance: MeshInstance3D
	var contact: Contact
	var width: float
	var mat: ShaderMaterial

	func place(pose: Transform3D, length: float, tiles: float) -> void:
		mesh_instance.global_transform = pose.scaled_local(Vector3(width, length, 1.0))
		mesh_instance.visible = true
		mat.set_shader_parameter("beam_tile_count", tiles)
