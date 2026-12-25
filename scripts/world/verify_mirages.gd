extends SceneTree

const Field := preload("res://scripts/world/mirage_field.gd")
const Sand := preload("res://scripts/world/quicksand_field.gd")
var failed := false


# No worker jobs during the synchronous fixture's teleport and teardown.
class TestTerrain extends TerrainManager:
	func ensure_loaded_at(_world_pos: Vector3) -> void:
		pass


func _initialize() -> void:
	call_deferred("_verify")


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _verify() -> void:
	var world := TerrainManager.new()
	for n in [0, 1, 13, 34, 40, 41, 99]:
		world.world_seed = n
		LevelRun.ensure(n)
		world._height_sampler = DuneHeight.new(n)
		var holes := Sand.plan(world).values()
		var sites := Field.plan(world, holes)
		var repeat := Field.plan(world, holes)
		_check(sites.size() >= 14 and sites.size() == repeat.size(), "Expected stable layout and at least two bags")
		var bag := {}
		var previous := -1
		var last := 0.0
		for i in sites.size():
			var site := sites[i]
			var west := -site.center.x
			var gap := Field.FIRST if i == 0 else Field.GAP
			_check(west - last >= gap.x and west - last <= gap.y, "Trial spacing outside expected range")
			_check(site.center == repeat[i].center and site.trial == repeat[i].trial, "Layout changed on retry")
			if i % Field.Mirage.Trial.size() == 0:
				bag.clear()
			_check(not bag.has(site.trial) and site.trial != previous, "Trial repeated in bag or at boundary")
			bag[site.trial] = true
			previous = site.trial
			last = west
			for hole in holes:
				var ahead: float = site.center.x - hole.center.x
				_check(absf(ahead) > hole.radius, "Mirage overlaps a sinkhole")
				_check(ahead < Field.Jump.APPROACH - hole.radius or ahead > Field.RAMP_END + hole.radius, "Ramp overlaps a sinkhole")
	world.free()
	await _lifecycle()
	if not failed:
		print("Mirage verification passed.")
	quit(1 if failed else 0)


func _lifecycle() -> void:
	var game := preload("res://scenes/game_world.tscn").instantiate()
	game.get_node("TerrainManager").set_script(TestTerrain)
	game.get_node("TerrainManager").stream_chunks = false
	root.add_child(game)
	# Drive the attempt signals and proximity checks without the weapon menu.
	paused = true
	var field := game.get_node("MirageField") as Field
	var director := field.director
	var rider := field.rider
	director.phase = EonDirector.Phase.RUNNING
	director.attempt_started.emit()
	_check(field.live == null and field.sites.is_empty(), "Normal runs have no trials")
	director.phase = EonDirector.Phase.RESCUE
	director._spawn_eon_at_ground(Vector3(-20000, 0, 0))
	director.attempt_started.emit()
	var site := field.sites[0]
	var center := Vector3(site.center.x, 10.0, site.center.y)
	rider.teleport_to(center + Vector3.RIGHT * 1501.0, -PI / 2.0)
	field._process(0.0)
	_check(field.live == null, "No announcement beyond 1500 m")
	rider.global_position = center + Vector3.RIGHT * 1500.0
	var storm := Node3D.new()
	game.add_child(storm)
	storm.add_to_group("sandstorm_walls")
	field._process(0.0)
	_check(field.live == null and not site.consumed, "Storm blocks the announcement without consuming the trial")
	storm.free()
	field._process(0.0)
	if field.live == null:
		_check(false, "Recovery did not load an eligible trial")
		return
	var weather := game.get_node("SandstormField")
	weather._spawn(center, Vector3.RIGHT, 45.0, 0)
	_check(weather._wall == null and weather._last_storm == 0, "Live trial blocks storm without starting cooldown")
	field.live._process(0.0)
	_check(not field.live.gathering[0].emitting, "Announcement precedes gathering")
	rider.global_position = center + Vector3.RIGHT * 1000.0
	field.live._process(0.0)
	_check(field.live.gathering[0].emitting, "Particles gather at 1000 m")
	_check(absf(field.live.rings[0].position.y) <= 0.6, "No distant height boost")
	var distant_scale := field.live.rings[0].scale
	rider.global_position = center + Vector3.RIGHT * 100.0
	field.live._process(0.0)
	_check(field.live.rings[0].scale.is_equal_approx(distant_scale), "Mirage size stays constant during approach")
	rider.global_position = center + Vector3.LEFT * 50.0
	field._process(0.0)
	rider.global_position = center + Vector3.RIGHT * 500.0
	field._process(0.0)
	_check(field.live == null and not site.consumed, "Backtracking cannot replay an ignored trial")
	director.attempt_started.emit()
	field._process(0.0)
	_check(field.live != null, "Ignored trial did not return on retry")
	var wrong := (field.live.odd_index + 1) % 3
	rider.global_position = field.live.rings[wrong].global_position
	field.live._process(0.0)
	_check(site.consumed and field.terrain.jump_dune == null, "Wrong choice must consume without a jump")
	director.attempt_started.emit()
	field._process(0.0)
	_check(field.live == null, "Consumed trial returned")
	var next := field.sites[1]
	rider.global_position = Vector3(next.center.x + 400.0, 10.0, next.center.y)
	field._process(0.0)
	rider.global_position = field.live.rings[field.live.odd_index].global_position
	field.live._process(0.0)
	_check(next.consumed and field.terrain.jump_dune != null, "Correct choice must consume and raise a jump")
	field._clear_trial()
	_check(field.trial_active(), "Ramp protects the reward after the mirage disappears")
	director.phase = EonDirector.Phase.RUNNING
	director.eon_collected.emit()
	_check(field.live == null and not field.is_processing(), "Collection must stop trials")
	paused = false
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	audio.track(game)
	game.free()
	_check(await audio.wait_for_release(self), "Mirage audio survived teardown")
