extends SceneTree

const Rifts := preload("res://scripts/world/rift_field.gd")
const Storm := preload("res://scripts/vfx/whirlwind.gd")
var failed := false

class TestTerrain extends TerrainManager:
	func ensure_loaded_at(_world_pos: Vector3) -> void:
		pass


func _check(condition: bool, message: String) -> void:
	if not condition and not failed:
		push_error(message)
		failed = true


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var towers: Array[float] = []
	for level in range(1, 41):
		towers.append(-level * 1000.0)
		var counts := [0, 0, 0]
		for roll in 100:
			counts[Rifts.difficulty(level, roll) - 1] += 1
		var expected := [10, 40, 50]
		if level <= 4:
			expected = [80, 20, 0]
		elif level <= 8:
			expected = [55, 35, 10]
		elif level <= 19:
			expected = [30, 50, 20]
		elif level <= 29:
			expected = [15, 50, 35]
		_check(counts == expected, "Difficulty at level %d" % level)
	var total := 0
	for seed_value in 500:
		var events := Rifts.plan(towers, 0, 0, 40000, seed_value, [Vector2(2000, 3000)])
		var previous := -1
		for event in events:
			var level := event.start / 1000
			_check(level > previous and level != 2, "Duplicate or blocked level")
			_check(event.start % 8 == 0 and event.start % 1000 >= 80 and event.start % 1000 <= 120, "Tower margins")
			_check(event.start + 800 <= 39760, "Pickup margin")
			previous = level
		total += events.size()
	var rate := float(total) / (500 * 38)
	print("Eligible rift rate %.2f%%" % (100.0 * rate))
	_check(absf(rate - 0.25) < 0.015, "Rift frequency")
	var game := preload("res://scenes/game_world.tscn").instantiate()
	var material: Material = game.get_node("TerrainManager").sand_material
	game.get_node("TerrainManager").set_script(TestTerrain)
	game.get_node("TerrainManager").sand_material = material
	game.get_node("TerrainManager").stream_chunks = false
	root.add_child(game)
	paused = true
	var manager := game.get_node("RiftField") as Rifts
	var director := manager.director
	var terrain := manager.terrain
	var rider := manager.rider
	while not director.startup_complete:
		await process_frame
	director.phase = EonDirector.Phase.RUNNING
	director.attempt_started.emit()
	_check(manager.pending.is_empty() and manager.fields.is_empty(), "Normal run rifts")
	director.phase = EonDirector.Phase.RESCUE
	director._spawn_eon_at_ground(Vector3(-20000, 0, 0))
	director.attempt_started.emit()
	manager.pending.clear()
	rider.freeze = false
	rider.set_piloted(true)
	for start in [4480, 8560]:
		var event := Rifts.Encounter.new()
		event.start = start
		event.tier = 3
		event.layout_seed = start
		manager.pending.append(event)
		rider.global_position = Vector3(-start - 42, 20, 0)
		rider.velocity = Vector3.LEFT * 30
		manager._process(0.016)
		if manager.fields.is_empty():
			_check(false, "No recovery field")
			break
		var field := manager.fields[0]
		for frame in 100:
			if field.built:
				break
			await process_frame
		_check(field.built, "Field build")
		var originals := {}
		for x in range(floori(float(-start - 800) / 256), floori(float(-start) / 256) + 1):
			var key := Vector2i(x, 0)
			var payload := ChunkBuilder.build(terrain._height_sampler, x, 0)
			payload.chunk_key = key
			var chunk := terrain._finalize_mesh(payload)
			terrain.add_child(chunk)
			terrain._active_chunks[key] = chunk
			originals[key] = chunk.get_node("SandSurface").mesh
		var wall := Node3D.new()
		game.add_child(wall)
		wall.add_to_group("sandstorm_walls")
		manager._process(0.016)
		_check(not field._started, "Storm must block openings")
		wall.free()
		rider.global_position = Vector3(-start - 42, 20, 0)
		rider.velocity = Vector3.LEFT * 30
		manager._process(0.016)
		_check(field._started and manager.crossing(), "Rift entry")
		var weather := game.get_node("SandstormField")
		weather._spawn(rider.global_position, Vector3.RIGHT, 40.0, 0, true)
		_check(not is_instance_valid(weather._wall), "Wrath started during a rift")
		# Backtracking may reload a chunk while the field is already open.
		var streamed := Vector2i(floori(float(-start - 400) / 256), -1)
		var incoming := ChunkBuilder.build(terrain._height_sampler, streamed.x, streamed.y)
		incoming.chunk_key = streamed
		var loaded := terrain._finalize_mesh(incoming)
		terrain.add_child(loaded)
		terrain._active_chunks[streamed] = loaded
		originals[streamed] = loaded.get_node("SandSurface").get_meta(Rifts.ORIGINAL)
		for key in originals:
			var surface: MeshInstance3D = terrain.sand_surfaces()[key]
			_check(surface.has_meta(Rifts.ORIGINAL), "Missing cut")
			if surface.visible:
				var arrays := surface.mesh.surface_get_arrays(0)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				for j in range(0, ids.size(), 6):
					var middle := (verts[ids[j]] + verts[ids[j + 4]]) * 0.5
					_check(not field._occupied(floori(-middle.x), floori(middle.z)), "Uncut triangle %s at %s" % [key, middle])
		_check(manager.gap_at(rider.global_position) == Vector3.INF, "Unsafe opening")
		_check(manager.has_entry_grace(), "Missing opening grace")
		var health := game.get_node("PlayerRig/PlayerHealth") as PlayerHealth
		health.take_damage(health.current + 10)
		_check(health.current == 1 and not rider.is_run_ended(), "Lethal damage during grace")
		health.heal(health.get_max())
		rider.global_position.x = -start - 770
		# Force fully open geometry independently of the rider's grace clock.
		field.advance(15.0)
		manager._process(1.99)
		_check(manager.has_entry_grace(), "Grace expired early")
		_check(manager.fall_gap_at(rider.global_position) == Vector3.INF, "Fall during grace")
		manager._process(0.01)
		_check(not manager.has_entry_grace(), "Grace extended by later waves")
		var lethal := Vector3.INF
		for x in range(start + 690, start + 790, 3):
			for z in range(-180, 180, 3):
				var sample := Vector3(-x, 0, z)
				if manager.fall_gap_at(sample) != Vector3.INF:
					lethal = sample
					break
			if lethal != Vector3.INF:
				break
		_check(lethal != Vector3.INF, "No lethal gaps after opening")
		if lethal == Vector3.INF:
			break
		if start == 4480:
			rider.global_position = lethal
			_check(rider._check_rift() and rider.is_run_ended(), "Rift should kill after grace")
			manager._process(0.5)
			_check(manager.gap_at(lethal) != Vector3.INF, "Terrain restored during death fall")
			director._show_death_overlay()
			await process_frame
			_check(manager.gap_at(lethal) != Vector3.INF, "Terrain restored before HUD update")
			await process_frame
			_check(manager.fields.is_empty() and manager.gap_at(lethal) == Vector3.INF, "Terrain not restored on death screen")
			director.request_try_again()
			director.phase = EonDirector.Phase.RESCUE
			manager.pending.clear()
			rider.freeze = false
			rider.set_piloted(true)
		else:
			director.phase = EonDirector.Phase.RUNNING
			director.eon_collected.emit()
		_check(manager.fields.is_empty() and manager.pending.is_empty(), "Rifts survived cleanup")
		_check(manager.gap_at(lethal) == Vector3.INF, "Stale collision")
		for key in originals:
			var surface: MeshInstance3D = terrain.sand_surfaces()[key]
			_check(surface.visible and surface.mesh == originals[key], "Terrain restoration")
		await process_frame
	director.phase = EonDirector.Phase.RESCUE
	var partial := Rifts.Encounter.new()
	partial.start = 10240
	partial.tier = 2
	manager.pending.append(partial)
	manager._process(0.016)
	_check(manager.fields.size() == 1 and not manager.fields[0].built, "Partial build")
	director.phase = EonDirector.Phase.RUNNING
	director.eon_collected.emit()
	await process_frame
	await process_frame
	_check(manager.get_child_count() == 0, "Cancelled field returned")
	for size in Storm.DIAMETERS:
		var storm := Storm.new()
		var lip := Vector2(-3500, 0)
		storm.configure(terrain, game.get_node("QuicksandField"), lip + Vector2(140, 0), size, size)
		storm.reserve_jump(lip)
		game.add_child(storm)
		for tick in 900:
			storm._physics_process(0.05)
			var p := Vector2(storm.global_position.x, storm.global_position.z)
			var closest := p.clamp(storm._ramp.position, storm._ramp.end)
			_check(p.distance_to(closest) >= 49.99 + size * 0.5, "Whirlwind reached ramp")
			_check(storm.pull_strength(Vector3(closest.x, storm.global_position.y, closest.y)) < 0.001, "Pull reached ramp")
		storm.free()
	game.queue_free()
	await create_timer(1.0, true).timeout
	await process_frame
	if not failed:
		print("Rift and Great Jump verification passed.")
	quit(int(failed))
