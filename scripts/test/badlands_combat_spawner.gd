extends EnemyStreamSpawner

## Keep the campaign's schedules, caps and enemy scaling. A ground
## unit needs a solid patch of rock or sand and a way across to the player.
const MAX_TRIES := 10
const Course := preload("res://scripts/test/biome_combat_run.gd")
const FOOTPRINT := 1.6
const MAX_GRADE := 0.65
var _probe := PhysicsShapeQueryParameters3D.new()


func _ready() -> void:
	super._ready()
	var shape := SphereShape3D.new()
	shape.radius = 0.85
	_probe.shape = shape
	_probe.collision_mask = 1 | 16  # Ground, formations and tower supports.


func _should_spawn(run_ended: bool) -> bool:
	var course := _director as Course
	if not course:
		return super._should_spawn(run_ended)
	return super._should_spawn(run_ended) and not course.towers.is_empty() \
			and _current_level() <= course.towers[-1].tower_index and not course.course_complete()


func _needs_footing(_origin: Vector3) -> bool:
	return true


func _spawn_one(track: Node3D, ahead: Vector2, spread: float, speed: float,
		level: int, scene: PackedScene) -> void:
	if _terrain == null:
		super._spawn_one(track, ahead, spread, speed, level, scene)
		return
	var facing := _facing_xz()
	var origin := track.global_position
	var check_origin := _needs_footing(origin)
	for attempt in MAX_TRIES:
		var offset := spawn_offset_along_facing(ahead.x, ahead.y, spread, _rng, facing)
		var p := _ground_candidate(origin, offset)
		p.y = _terrain.sample_height(p.x, p.z)
		# The first pack can already be in the cliffs while the rider is
		# still on the dunes on the other side of a campaign boundary.
		if check_origin or _needs_footing(p):
			if not _has_footing(p):
				continue
			# Leapers already plan a ballistic arc over intervening ridges.
			if scene != LeaperPillScene and not _can_cross(origin, p):
				continue
		var unit := _take_ground_actor(scene)
		add_child(unit)
		unit.global_position = p
		unit.configure(_terrain, track, speed)
		_apply_enemy_scaling(unit, level)
		_active.append(unit)
		return


func _ground_candidate(origin: Vector3, offset: Vector2) -> Vector3:
	return origin + Vector3(offset.x, 0.0, offset.y)


func _has_footing(p: Vector3) -> bool:
	for delta in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var y := _terrain.sample_height(p.x + delta.x * FOOTPRINT, p.z + delta.y * FOOTPRINT)
		if absf(y - p.y) > FOOTPRINT * MAX_GRADE:
			return false
	var cliffs := _terrain.formation_clearance_at(p.x)
	if cliffs and not cliffs.open_ground(p):
		return false
	_probe.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 1.2)
	return get_world_3d().direct_space_state.intersect_shape(_probe, 1).is_empty()


func _can_cross(origin: Vector3, spawn: Vector3) -> bool:
	var distance := Vector2(origin.x - spawn.x, origin.z - spawn.z).length()
	var steps := maxi(1, ceili(distance / 7.0))
	var last := spawn.y
	for i in range(1, steps + 1):
		var sample := spawn.lerp(origin, float(i) / steps)
		var ground := _terrain.sample_height(sample.x, sample.z)
		if absf(ground - last) > MAX_GRADE * distance / steps:
			return false
		last = ground
	return true
