extends SceneTree

## godot --headless --max-fps 60 --script res://scripts/test/benchmark_badlands_streaming.gd
## Measure terrain work on the CPU independently of combat and rendering.
## Use a real frame cap. Accelerated simulation would outrun the workers.
## Append -- --slow-builds to add 200 ms per worker job on the dense approaches.
const SCENE := preload("res://scenes/test/badlands_combat_test.tscn")
const Terrain := preload("res://scripts/test/badlands_combat_terrain.gd")


class Meter extends Terrain:
	var target := Vector3(-5850, 0, 208)
	var mesh_us: Array[int] = []
	var collision_us: Array[int] = []
	var build_us: Array[int] = []
	var frame_us: Array[int] = []
	var generated := 0
	var last_mesh_time: int
	var last_mesh_key: Vector2i
	var last_collision_name: StringName
	var last_end: int
	var slow_events: Array[String] = []
	var slow_builds := false
	var staged_at: Dictionary[Vector2i, int] = {}

	func _get_track_position() -> Vector3:
		return target

	func _process(delta: float) -> void:
		var old_window := _resident
		var previous_meshes := mesh_us.size()
		var previous_collisions := collision_us.size()
		var t := Time.get_ticks_usec()
		super(delta)
		var end := Time.get_ticks_usec()
		var mesh := previous_meshes != mesh_us.size()
		var physics := previous_collisions != collision_us.size()
		if mesh:
			last_mesh_time = end
		if old_window != _resident or mesh or physics:
			frame_us.append(end - t)
		# Keep slow frames attributable even if a stall happens only once.
		# Store the details until the run ends so logging can't delay a crossing.
		if not get_tree().paused and last_end > 0 and (end - t > 16667 or t - last_end > 50000):
			slow_events.append("At %d ms, target %s, gap before terrain %.3f ms, terrain %.3f ms, mesh %s %.3f ms, collision %s %.3f ms" % [
				t / 1000, target, (t - last_end) / 1000.0, (end - t) / 1000.0,
				str(last_mesh_key) if mesh else "-", mesh_us[-1] / 1000.0 if mesh else 0.0,
				str(last_collision_name) if physics else "-", collision_us[-1] / 1000.0 if physics else 0.0])
		last_end = 0 if get_tree().paused else end

	func _build_chunk_async(key: Vector2i) -> void:
		var t := Time.get_ticks_usec()
		if slow_builds:
			OS.delay_msec(200)
		super(key)
		_record.call_deferred(key, t, Time.get_ticks_usec() - t)

	func _record(key: Vector2i, start: int, elapsed: int) -> void:
		if elapsed > 500000 and not get_tree().paused:
			slow_events.append("At %d ms, worker %s took %.3f ms" % [start / 1000, key, elapsed / 1000.0])
		build_us.append(elapsed)
		generated += 1

	func _finalize_mesh(payload: Dictionary) -> Node3D:
		var t := Time.get_ticks_usec()
		var chunk := super(payload)
		mesh_us.append(Time.get_ticks_usec() - t)
		last_mesh_key = payload.chunk_key
		return chunk

	func _stash(key: Vector2i, chunk: Node3D) -> void:
		if not chunk.visible:
			staged_at[key] = Time.get_ticks_usec()
			for child in chunk.get_children():
				if child is StaticBody3D:
					assert(child.collision_layer == 0 and child.collision_mask == 0, "Premature terrain collision")
		super(key, chunk)

	func _finalize_collisions() -> void:
		if _collision_pending.is_empty():
			return
		var entry := _collision_pending[0]
		var count := _collision_pending.size()
		var index: int = entry.get("index", 0)
		if entry.has("ahead") and index == 0:
			assert(_pending_chunks.get(entry.key) == -1, "Uncollected terrain worker")
		var t := Time.get_ticks_usec()
		super()
		if count != _collision_pending.size() or index != entry.get("index", 0):
			collision_us.append(Time.get_ticks_usec() - t)
			last_collision_name = entry.chunk.name


func _initialize() -> void:
	_run.call_deferred()


func _wait_for_window(meter: Meter) -> bool:
	var deadline := Time.get_ticks_msec() + 90000
	while not meter.course_ready() or not meter._collision_pending.is_empty():
		if Time.get_ticks_msec() > deadline:
			push_error("Streaming timed out at %s" % meter.target)
			quit(1)
			return false
		await process_frame
	if meter._active_chunks.size() > 56 or meter._active_chunks.size() != meter._height_sampler.cliff_grids.size():
		push_error("Unexpected resident chunk or height grid count")
		quit(1)
		return false
	for key_x in range(meter._resident.position.x, meter._resident.end.x):
		for key_z in range(meter._resident.position.y, meter._resident.end.y):
			var key := Vector2i(key_x, key_z)
			if not meter._active_chunks.has(key) or not meter._height_sampler.cliff_grids.has(key):
				push_error("Missing resident mesh or grid at %s" % key)
				quit(1)
				return false
			var chunk: Node3D = meter._active_chunks[key]
			if not chunk.visible or chunk.get_meta("collision_pending") \
					or chunk.get_node("TerrainCollision").get_child_count() == 0:
				push_error("Inactive terrain at %s" % key)
				quit(1)
				return false
			for child in chunk.get_children():
				if child is StaticBody3D and (child.collision_layer != 1 or child.collision_mask != 1):
					push_error("Inactive collider %s at %s" % [child.name, key])
					quit(1)
					return false
	return true


func _report(label: String, values: Array[int]) -> void:
	if values.is_empty():
		return
	values.sort()
	var n := values.size()
	var median := (values[(n - 1) / 2] + values[n / 2]) / 2000.0
	print("%s n=%d median=%.3f p95=%.3f max=%.3f ms" % [label, n, median,
		values[ceili(0.95 * n) - 1] / 1000.0, values[-1] / 1000.0])


func _frame_report(label: String, values: Array[int]) -> void:
	_report(label, values)
	var over := 0
	var total := 0
	for usec in values:
		total += usec
		if usec > 16667:
			over += 1
	print("Total main thread work %.2f ms, frames over 16.67 ms %d" % [total / 1000.0, over])


func _run() -> void:
	var meter := Meter.new()
	meter.world_seed = 7241
	var state := SCENE.get_state()
	for i in state.get_node_count():
		if state.get_node_name(i) != &"TerrainManager":
			continue
		for j in state.get_node_property_count(i):
			if state.get_node_property_name(i, j) == &"sand_material":
				meter.sand_material = state.get_node_property_value(i, j)
	var start := Time.get_ticks_msec()
	paused = true
	root.add_child(meter)
	if not await _wait_for_window(meter):
		return
	print("Initial window %d ms, %d worker builds" % [Time.get_ticks_msec() - start, meter.generated])
	var ride: Array[int] = []
	var west: Array[int] = []
	var west_mesh: Array[int] = []
	var returns: Array[int] = []
	var all_frames: Array[int] = []
	for turn in 2:
		var center := -23 if turn == 0 else -42
		if turn == 1:
			paused = true
			meter.target.x = (center + 0.5) * ChunkBuilder.CHUNK_SIZE
			if not await _wait_for_window(meter):
				return
		print("Section ", turn + 1, " grid ", ChunkBuilder.verts_per_side_for_chunk(center))
		meter.mesh_us.clear()
		meter.collision_us.clear()
		meter.frame_us.clear()
		meter.build_us.clear()
		meter.slow_builds = turn == 1 and OS.get_cmdline_user_args().has("--slow-builds")
		paused = false
		# Approach three fresh boundaries at 35 m/s in wall time. Include
		# any background preparation frames in the main thread timings.
		for step in 3:
			var edge := (center - step) * ChunkBuilder.CHUNK_SIZE
			var approach := Time.get_ticks_usec()
			while meter.target.x >= edge:
				meter.target.x = edge + 154.0 - 35.0 * (Time.get_ticks_usec() - approach) / 1e6
				if meter.target.x >= edge:
					await process_frame
			var crossing := Time.get_ticks_usec()
			# Sample the cache before the next frame activates the west column.
			var window := meter._window()
			var prepared := 0
			var last_ready := 0
			for row in range(window.position.y, window.end.y):
				var key := Vector2i(window.position.x, row)
				if meter._recent.has(key) and meter.staged_at.has(key):
					prepared += 1
					last_ready = maxi(last_ready, meter.staged_at[key])
			if not await _wait_for_window(meter):
				return
			ride.append(Time.get_ticks_usec() - crossing)
			print("Prepared ", prepared, "/", window.size.y, " tiles, full strip lead ms ",
					(crossing - last_ready) / 1000.0 if prepared == window.size.y else 0.0)
			print("Moving crossing ", step, " ms ", ride[-1] / 1000.0)
		meter.slow_builds = false
		_frame_report("Main thread during approach and crossing", meter.frame_us.duplicate())
		# Abrupt moves give the streamer no advance notice. Then oscillate
		# across a lateral boundary to exercise cache eviction and reuse.
		center -= 3
		for k in 9:
			var t := Time.get_ticks_usec()
			var before := meter.generated
			meter.target.x = (center - mini(k + 1, 3) + 0.5) * ChunkBuilder.CHUNK_SIZE
			meter.target.z = 264.0 if k >= 3 and k % 2 == 1 else 208.0
			if not await _wait_for_window(meter):
				return
			var elapsed := Time.get_ticks_usec() - t
			if k < 3:
				# Last visible mesh and final collision can land on different frames.
				west_mesh.append(maxi(0, meter.last_mesh_time - t))
				west.append(elapsed)
			else:
				returns.append(elapsed)
			print("window ", meter._resident.position, " ms ", elapsed / 1000.0,
				" built ", meter.generated - before, " resident ", meter._active_chunks.size())
		_report("Worker build", meter.build_us)
		_report("Attach mesh", meter.mesh_us)
		_report("Attach collision", meter.collision_us)
		all_frames.append_array(meter.frame_us)
		_frame_report("Main thread attach frames", meter.frame_us)
	_frame_report("Both sections", all_frames)
	_report("Moving crossing", ride)
	_report("Abrupt column meshes", west_mesh)
	_report("Abrupt column", west)
	_report("Lateral crossing", returns)
	print("Total worker builds ", meter.generated)
	for event in meter.slow_events:
		print(event)
	meter.queue_free()
	await process_frame
	await process_frame
	quit()
