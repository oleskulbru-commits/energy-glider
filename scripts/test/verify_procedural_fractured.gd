extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_procedural_fractured.gd
const Fixture := preload("res://scripts/test/terrain_fixture.gd")
const Flight := preload("res://scripts/test/procedural_fractured_test.gd")
const Terrain := Flight.Generated
var _course: Flight
var _terrain: Terrain
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error("Seed %d  %s" % [_terrain.world_seed, message] if is_instance_valid(_terrain) else message)
		_failed = true


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = key
	root.push_input(event)


func _wait_for_load() -> void:
	# Headless frames can run thousands of times per second while the worker
	# threads build the map. Measure the timeout in real time.
	var deadline := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if not _course.loading.visible and _terrain.course_ready():
			await physics_frame
			return
	_check(false, "Terrain loading timed out after 15 seconds")


func _run() -> void:
	await _verify_course()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Procedural Fractured Wasteland audio survived teardown")
	if not _failed:
		print("Procedural Fractured Wasteland verification passed.")
	quit(1 if _failed else 0)


func _verify_course() -> void:
	var scene := Fixture.fractured(true)
	# Isolate route geometry and jump timing from enemy hits.
	scene.get_node("SubViewport/Course/Combat").enabled = false
	root.add_child(scene)
	current_scene = scene
	var layouts := {}
	# Check both bounded fallbacks even when every preset accepts a random fork.
	var rng := RandomNumberGenerator.new()
	rng.seed = 107
	for central_fault in [false, true]:
		var fallback := Terrain.Plan.Fork.new(rng, central_fault, true)
		_check(fallback.rideable() and fallback.crossover != central_fault, "Unsafe fallback")
	for s in Flight.SEEDS:
		_course = current_scene.get_node("SubViewport/Course")
		_terrain = _course.terrain as Terrain
		await _wait_for_load()
		_check(_terrain.world_seed == s, "Failed to switch seeds")
		var key := 0
		for fork in _terrain.plan.forks:
			key = key * 4 + int(fork.split > 0.0) + 2 * int(fork.join == fork.extent)
			_check(fork.rideable(), "Unsafe fork")
		layouts[key] = true
		_check_plate_sizes()
		_check_plate_caps()
		_check_cliff_walls()
		_check_terrain()
		_check_dodge_room()
		if s == Flight.SEEDS.front():
			_check_fault_features()
			await _check_map_and_streaming()
			await _check_miss()
		await _check_ramps()
		await _cross(false)
		await _cross(true)
		if s != Flight.SEEDS.back():
			_press(KEY_N)
			for frame in 2400:
				await process_frame
				if current_scene != null and not is_instance_valid(_course):
					break
			if current_scene == null or is_instance_valid(_course):
				_check(false, "Next seed failed to load")
				return
	_check(layouts.size() >= 3, "Presets repeat the same fork layout")


func _check_plate_sizes() -> void:
	var plan := _terrain.plan
	var crossover_count := 0
	for fork in plan.forks:
		if fork.crossover:
			crossover_count += 1
			_check(is_equal_approx(fork.offset(fork.split, false), fork.offset(fork.split, true)), "Missed junction")
			var before := fork.offset(fork.split - 60.0, false) - fork.offset(fork.split - 60.0, true)
			var after := fork.offset(fork.split + 60.0, false) - fork.offset(fork.split + 60.0, true)
			_check(before * after < 0.0, "Routes do not exchange sides")
	_check(crossover_count == 1, "Expected one mid-route junction")

	# Check the actual cells, including the two halves of any joined shelf.
	# Counting the overlap twice gives an upper bound before rim erosion.
	var slabs := Terrain.Slabs.new()
	slabs._configure(_terrain._height_sampler as Terrain.Field)
	var belt := Rect2(-Terrain.Plan.CENTER - 530.0, -510.0, 1060.0, 1020.0)
	var sample_bounds := belt.grow(100.0)
	var nearby := slabs._neighbours(sample_bounds)
	var middle: Array[float] = []
	var flanks: Array[float] = []
	var large_targets := PackedVector2Array()
	var areas := {}
	var low := INF
	var high := 0.0
	var checked := 0
	var rough := 0
	for site in nearby:
		var on_route := site.kind != Terrain.Plan.Kind.BROKEN
		if not on_route and not sample_bounds.has_point(site.p):
			continue
		# Check the actual size choices before clearance constraints reshape them.
		var target := slabs._target_area(site, nearby) if on_route else site.target_area
		if target > Terrain.Slabs.LARGE_AREA:
			for p in large_targets:
				_check(site.p.distance_to(p) > Terrain.Slabs.LARGE_SPACING, "Adjacent large size rolls")
			large_targets.append(site.p)
		_check(site.joined.size() <= 1, "More than two plates merged")
		var pieces: Array[PackedVector2Array] = []
		var cell := slabs._cell(site, nearby, pieces)
		for piece in pieces:
			var center := Vector2.ZERO
			for point in piece:
				center += point
			center = site.p + center / piece.size()
			if belt.has_point(center):
				var band := middle if absf(center.y) < 170.0 else flanks
				band.append(slabs._area(piece))
		var area := slabs._area(cell)
		areas[site.p] = area
		if site.joined.is_empty() or areas.has(site.joined[0]):
			if not site.joined.is_empty():
				area += areas[site.joined[0]]
			if belt.has_point(site.p):
				var band := middle if absf(site.p.y) < 170.0 else flanks
				band.append(area)
			if on_route:
				low = minf(low, area)
				high = maxf(high, area)
	for site in plan.sites:
		# Sample the collision surface away from rims, ramps and the dunes.
		if site.slope != Vector2.ZERO or absf(site.p.x + Terrain.Plan.CENTER) > 435.0:
			continue
		var top := -INF
		var bottom := INF
		for i in 12:
			var p := site.p + Vector2.from_angle(i * TAU / 12.0) * 17.0
			var height := _terrain.sample_height(p.x, p.y) - _terrain.lip_height(p.x, p.y)
			_check(height >= -Terrain.OPEN_DROP, "Hole inside landing at %s" % p)
			top = maxf(top, height)
			bottom = minf(bottom, height)
		checked += 1
		if top - bottom >= 1.0:
			rough += 1
	_check(high < 26000 and high > 2.0 * low, "Plate footprints too large or too uniform")
	_check(checked > 0 and rough * 2 >= checked, "Flat landing surfaces")
	# A run of huge plates along the guide can hide behind a good global size range.
	var central_share := _large_plate_share(middle)
	var outer_share := _large_plate_share(flanks)
	_check(absf(central_share - outer_share) < 0.20, "Large plates cluster in one band")


func _large_plate_share(areas: Array[float]) -> float:
	var compact := 0
	var broad := 0
	var large := 0.0
	var total := 0.0
	for area in areas:
		total += area
		if area < 2500.0:
			compact += 1
		elif area > Terrain.Slabs.LARGE_AREA:
			broad += 1
			large += area
	# Each band should favour medium plates. Allow sampling variation and
	# the extra room required by the shared tower and ramp landings.
	var count := areas.size()
	var medium := count - compact - broad
	_check(total > 0.0 and large > 0.1 * total and compact * 10 >= count, "Missing plate size variety")
	_check(medium * 2 > count, "Medium plates no longer dominate the crossing")
	return large / maxf(1.0, total)


# A rim that doubles back can invert the triangles supporting the glider.
# Check the flanks as well as the two routes, including the new low shelves.
func _check_plate_caps() -> void:
	var checked := 0
	var contacts := 0
	var field := _terrain._height_sampler as Terrain.Field
	var low := INF
	var high := -INF
	var marked := false
	var decorated := false
	for key: Vector2i in _terrain._active_chunks:
		var chunk: Node3D = _terrain._active_chunks[key]
		var crust := chunk.get_node_or_null("Crust") as MeshInstance3D
		if crust == null:
			continue
		decorated = decorated or chunk.has_node("Sandfalls")
		var mesh := crust.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = mesh[Mesh.ARRAY_COLOR]
		var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
		# Verify a sparse sample of the actual render data, including caps
		# which are only partly over sand. Open drops have no shelf sample.
		for i in range(0, vertices.size(), 53):
			if colors[i].g < 0.99:
				continue
			var v := vertices[i]
			var weight := field.badlands_weight(v.x, v.z)
			var shelf := Vector2.ZERO
			if mesh[Mesh.ARRAY_TEX_UV2] != null:
				shelf = mesh[Mesh.ARRAY_TEX_UV2][i]
			if field.excavation(v, weight) > 0.0:
				_check(shelf == Vector2.ZERO, "Sand blend over a chasm at %s" % v)
			elif weight >= 0.48 and weight < 1.0:
				_check(shelf.is_equal_approx(Vector2(field.sheet(v.x, v.z), weight)),
					"Incorrect sand height or coverage at %s" % v)
				contacts += 1
		var indices: PackedInt32Array = mesh[Mesh.ARRAY_INDEX]
		for i in range(0, indices.size(), 3):
			var a := indices[i]
			var b := indices[i + 1]
			var c := indices[i + 2]
			# The lip sits at V = 0. Even the coarsest flank samples should
			# not stretch a single profile across a long missing run of rim.
			if uv[a].y == 0.0 and uv[c].y == 0.0:
				var edge := vertices[c] - vertices[a]
				if Vector2(edge.x, edge.z).length() > 8.0:
					_check(false, "Stretched cliff edge at %s" % vertices[a])
					return
			if colors[a].g < 0.99 or colors[b].g < 0.99 or colors[c].g < 0.99:
				continue
			if (vertices[c] - vertices[a]).cross(vertices[b] - vertices[a]).y <= 0.0:
				_check(false, "Folded plate at %s" % vertices[a])
				return
			checked += 1
			marked = marked or colors[a].a < 0.4
			# Cast through a sparse sample of the actual caps. Exclude the
			# buried edges where the broken rock transitions into dunes.
			if i % 93 != 0 or colors[a].r < 0.97:
				continue
			var point := (vertices[a] + vertices[b] + vertices[c]) / 3.0
			if absf(point.z) > 510.0 or absf(point.x + Terrain.Plan.CENTER) > 530.0:
				continue
			var ground := _terrain.sample_height(point.x, point.z)
			var lip := _terrain.lip_height(point.x, point.z)
			if lip - ground > Terrain.OPEN_DROP:
				_check(false, "Solid shelf reads as a chasm at %s" % point)
				return
			# Ignore outcrops on the plates when measuring regional relief.
			if absf(ground - point.y) < 0.5:
				var relief := ground - lip + _terrain.plan.geology.fold(point.x, point.z)
				low = minf(low, relief)
				high = maxf(high, relief)
	_check(checked > 0, "No plate surfaces to check")
	_check(contacts > 0, "No sand contacts to check")
	_check(low < -8.0 and high > 30.0, "Missing sunken basin or pressure ridge")
	_check(marked and decorated, "Missing launch markings or sandfalls")


# Sample a chunk beside a ramp. Match by position since the UV wrap
# intentionally duplicates a column. Only the buried base can stay open.
func _check_cliff_walls() -> void:
	if _terrain.plan.ramps.is_empty():
		return # The ramp tests report missing ramps.
	var point := _terrain.plan.ramps[0].slab.p
	var key := _terrain._world_to_chunk(Vector3(point.x, 0.0, point.y))
	var slabs := Terrain.Slabs.new()
	var mesh := slabs.build(_terrain._height_sampler as Terrain.Field, key)
	if mesh.is_empty():
		_check(false, "Missing cliff mesh at first ramp")
		return
	var points: PackedVector3Array = mesh[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = mesh[Mesh.ARRAY_TEX_UV]
	for indices: PackedInt32Array in [mesh[Mesh.ARRAY_INDEX], slabs.distant_indices]:
		var edges := {}
		var layered := false
		for i in range(0, indices.size(), 3):
			for j in 3:
				var a := indices[i + j]
				var b := indices[i + (j + 1) % 3]
				if maxf(uv[a].y, uv[b].y) <= 0.0 or minf(uv[a].y, uv[b].y) >= Terrain.Slabs.WALL_DEPTH:
					continue
				if uv[a].y > 9.0 and uv[a].y < Terrain.Slabs.WALL_DEPTH:
					layered = true
				if not edges.erase([points[b], points[a]]):
					edges[[points[a], points[b]]] = true
		_check(layered, "Missing deeper cliff ledges")
		_check(edges.is_empty(), "Open seam in cliff wall mesh")
	var chunk: Node3D = _terrain._active_chunks[key]
	var beds := chunk.get_node_or_null("DeepBeds") as MeshInstance3D
	_check(beds != null and beds.material_override == _terrain._surface, "Missing textured lower cliff")
	# The headless renderer discards uploaded per-instance transforms. Check
	# the actual placement arrays before upload and the batch sizes after it.
	var abyss: Terrain.Slabs.Outcrops.Abyss = slabs.details.get(Terrain.Slabs.Outcrops.ABYSS)
	_check(abyss != null, "Missing deep formations")
	if abyss:
		for kind in 2:
			var id := "FaultPillars" if kind == 0 else "SlippedBlocks"
			var items := abyss._pillars if kind == 0 else abyss._blocks
			var batch := chunk.get_node_or_null(id) as MultiMeshInstance3D
			_check(batch != null and batch.multimesh.use_custom_data
				and batch.multimesh.instance_count == items.size(), "Missing instances for " + id)
			for i in items.size():
				var rim: float = abyss._rims[kind][i]
				_check(rim - items[i].origin.y > Flight.WastelandGlider.FATAL_DROP, "Deep rock in flight corridor")


func _check_terrain() -> void:
	for tower in _course.towers:
		var p := tower.global_position
		var ground := _terrain.sample_height(p.x, p.z) + UpgradeTower.GROUND_OFFSET
		_check(absf(p.y - ground) < 0.01, "Floating " + tower.name)
		_check(_terrain.region_at(p) == (1.0 if tower.tower_index == 2 else 0.0), "Wrong biome")
	# A deep seam can run along the line of travel. Sample a swath across
	# the old pits to distinguish that seam from a huge missing slab.
	var longest := 0
	var span := 0
	for west in range(640, 1860, 2):
		var depth := _terrain.lip_height(-west, 0) - _terrain.sample_height(-west, 0)
		span = span + 2 if depth > 175.0 else 0
		longest = maxi(span, longest)
	_check(longest >= 48, "Straight crossing needs a detour, longest seam %d m" % longest)
	for start in [700, 1400]:
		var missing := 0
		for west in range(start, start + 400, 4):
			var clear := false
			for z in range(-44, 45, 11):
				if _terrain.lip_height(-west, z) - _terrain.sample_height(-west, z) <= Terrain.OPEN_DROP:
					clear = true
					break
			missing = 0 if clear else missing + 4
			_check(missing < 72, "Missing central rock near %d m" % west)


func _check_dodge_room() -> void:
	# Check the actual collision on both sides of the guide. A narrow
	# side branch of a fault can sneak between two otherwise joined plates.
	for fast in [false, true]:
		var expected := _terrain.plan.jump_count(fast)
		_check(expected >= (10 if fast else 7) and expected <= 12, "Wrong number of planned crossings")
		for offset: float in [-15.0, 0.0, 15.0]:
			var open := false
			var gaps := 0
			for west in range(600, 1901):
				var z := _terrain.plan.route_z(west, fast) + offset
				var depth := _terrain.lip_height(-west, z) - _terrain.sample_height(-west, z)
				if depth > Terrain.OPEN_DROP and not open:
					gaps += 1
				open = depth > Terrain.OPEN_DROP
			_check(gaps == expected, "%d gaps at %d m offset on %s" % [
				gaps, offset, "long jumps" if fast else "shelves"])


# Verify the same bank selection used by the chunk workers against the
# live terrain collider. Sample across the crown as well as both ends.
func _check_fault_features() -> void:
	var field := _terrain._height_sampler as Terrain.Field
	var teeth := false
	var spans := 0
	for x in range(-6, -3):
		for z in range(-1, 1):
			var slab := Terrain.Slabs.new()
			slab.build(field, Vector2i(x, z))
			for id in [Terrain.Slabs.Outcrops.SHINGLE, Terrain.Slabs.Outcrops.VEIN]:
				for flake: Transform3D in slab.details.get(id, []):
					_check(flake.basis.y.normalized().y >= 0.86, "Unsupported rim flake at %s" % flake.origin)
			var rocks: Terrain.Slabs.Outcrops.Formations = slab.details.get(Terrain.Slabs.Outcrops.FORMATIONS)
			if not rocks:
				continue
			if not teeth:
				for uv in rocks._tones:
					if uv.y > 0.5:
						teeth = true
						break
			if rocks.span.is_empty():
				continue
			spans += 1
			for i in 13:
				var p := rocks.span[0].lerp(rocks.span[1], i / 12.0)
				var ground := _terrain.sample_height(p.x, p.z)
				_check(slab._route_distance(Vector2(p.x, p.z)) > 25.0, "Stone span obstructs a jump")
				_check(absf(ground - p.y) < 2.0 and _terrain.lip_height(p.x, p.z) - ground <= Terrain.OPEN_DROP,
						"Missing stone span support at %s" % p)
	_check(teeth and spans > 0, "No basalt columns or surviving spans near the crossing")
	var plume := _terrain._plume.material as ShaderMaterial
	_check(plume.get_shader_parameter("geothermal") == true, "Missing geothermal plumes")
	var density := _terrain._outcrops._stone.get_shader_parameter("density") as float
	_check(_terrain._outcrops._cascade.get_shader_parameter("density") == density, "Sandfall density mismatch")


func _check_rock_haze() -> void:
	var haze: Color = _terrain._surface.get_shader_parameter("atmosphere")
	var horizon := _terrain._horizon
	_check(horizon.mesh != null and horizon.get_child_count() == 0, "Expected a visual-only skyline mesh")
	_check(not _terrain.surveying or not horizon.visible, "Skyline visible in survey view")
	var dunes := _terrain._distant_dunes.material_override as ShaderMaterial
	if horizon.visible:
		_check(horizon.stone.get_shader_parameter("horizon_color") == dunes.get_shader_parameter("horizon_color"),
			"Skyline and distant sand have different sky colours")
	_check(dunes.get_shader_parameter("resident_floor") <= -Terrain.FloorField.CHASM_DEPTH,
		"Distant dunes can cap a deep fissure")
	_check(_terrain._outcrops._stone.get_shader_parameter("atmosphere") == haze,
		"Outcrops must share the cliff haze")
	var strata := _terrain._outcrops.strata
	_check(strata.get_shader_parameter("atmosphere") == haze, "Exposed beds must share the cliff haze")
	_check(strata.get_shader_parameter("texels_per_metre") == _terrain._outcrops._stone.get_shader_parameter("density"),
		"Rock and plate texel densities differ")
	for channel: String in Terrain.SANDSTONE_TILES:
		_check(strata.get_shader_parameter(channel) == Terrain.SANDSTONE_TILES[channel],
			"Missing rock scan " + channel)
	_check((haze.a == 0.0) == _terrain.surveying, "Haze must clear in map view and return in flight")


func _formation_shapes() -> Dictionary:
	var shapes := {}
	for key: Vector2i in _terrain._active_chunks:
		if not _terrain.BASIN.has_point(key):
			continue
		var chunk: Node3D = _terrain._active_chunks[key]
		var rocks := chunk.get_node_or_null("RockFormations") as MeshInstance3D
		if rocks:
			_check(rocks.mesh.surface_get_material(0) == _terrain._outcrops.strata, "Missing layered outcrop material")
			var arrays := rocks.mesh.surface_get_arrays(0)
			shapes[key] = hash([arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX]])
	return shapes


func _check_map_and_streaming() -> void:
	_check_rock_haze()
	var horizon := _terrain._horizon
	var anchor := Vector3(-Terrain.Plan.CENTER, 0.0, 0.0)
	for x: float in [0.0, -410.0, -900.0, -1250.0, -1800.0, -2120.0, -2500.0]:
		horizon.follow(Vector3(x, 35.0, _terrain.plan.route_z(-x)))
		_check(horizon.visible and horizon.position.is_equal_approx(anchor),
			"Skyline moved or vanished at %s" % x)
	horizon.follow(_terrain._get_track_position())
	_press(KEY_M)
	await _wait_for_load()
	_check(_terrain.surveying and _course._overview.current and _course.glider.freeze, "Map did not pause flight")
	_check_rock_haze()
	_press(KEY_M)
	await _wait_for_load()
	_check(_course.rig.get_follow_camera().current and not _course.glider.freeze, "Failed to return to flight")
	_check_rock_haze()
	var field := _terrain._height_sampler as Terrain.Field
	var formations := _formation_shapes()
	_check(not formations.is_empty(), "No rock formations generated")
	var before := _terrain.sample_height(-1250.0, 0.0)
	for p: Vector3 in [Vector3(-450, 0, 1600), Vector3(-450, 0, -1900), Vector3(-1250, 0, 0)]:
		_course._jump_facing(p, PlayerRig.SPAWN_YAW_WEST)
		await _wait_for_load()
		_check(_course.glider.global_position.y > _terrain.lip_height(p.x, p.z) - 1.0, "Spawn under a plate")
		_check(field.cliff_grids.has(_terrain._world_to_chunk(p)), "Missing streamed slab field")
		for key in field.cliff_grids:
			_check(_terrain._active_chunks.has(key), "Retained an unloaded grid")
	_check(is_equal_approx(before, _terrain.sample_height(-1250.0, 0.0)), "Terrain changed on return")
	_check(_terrain._horizon.visible, "Skyline failed to return with the slab field")
	_check(_formation_shapes() == formations, "Rock formations changed after streaming back")


func _check_miss() -> void:
	_press(KEY_2)
	await _wait_for_load()
	var g := _course.glider as Flight.WastelandGlider
	Input.action_press("move_forward")
	for tick in 1800:
		await physics_frame
		if g.is_run_ended():
			break
	Input.action_release("move_forward")
	_check(g.get_end_reason() == "death" and _course._fall.visible, "Riding straight did not cause a fall")
	_check(g.fall_depth >= g.FATAL_DROP, "Died before falling into the crevasse")
	var fall := _course._descent
	_check(fall.active and _course._fall.modulate.a < 0.01, "Death text covered the falling glider")
	var camera := _course.rig.get_follow_camera()
	_check(camera.global_position.y > g.global_position.y + g.fall_depth, "Camera dropped into the abyss")
	for frame in 104:
		await physics_frame
	_check(not fall.visible and _course._fall.modulate.a > 0.99, "Death overlay did not follow thruster fade")
	for key in [KEY_4, KEY_5, KEY_6]:
		_press(key)
		await _wait_for_load()
		_check(not _course._fall.visible and not g.is_run_ended() and g.is_grounded(), "Unsafe retry")
		_check(not fall.active and g.get_node("Visual").visible, "Fall presentation survived retry")


func _check_ramps() -> void:
	var g := _course.glider as Flight.WastelandGlider
	var ramps := _terrain.plan.ramps
	var spans := 0
	_check(ramps.size() == Flight.RAMP_KEYS.size(), "Missing ramp on a fork")
	for i in ramps.size():
		var ramp := ramps[i]
		var direction := ramp.start.direction_to(ramp.target)
		_press(Flight.RAMP_KEYS[i])
		await _wait_for_load()
		var site := ramp.slab.p
		var key := _terrain._world_to_chunk(Vector3(site.x, 0.0, site.y))
		var chunk: Node3D = _terrain._active_chunks[key]
		for span in chunk.find_children("SeveredSpan*", "MeshInstance3D", false, false):
			var bridge := span as MeshInstance3D
			var location := Vector2(bridge.position.x, bridge.position.z)
			if location.distance_to(ramp.lip) < 3.0:
				spans += 1
				_check(bridge.mesh.get_aabb().end.y < 0.0, "Broken deck above launch lip")
				_check(bridge.material_override == _terrain._outcrops._steel, "Missing span finish")
				var surface := bridge.mesh.surface_get_arrays(0)
				var light: PackedByteArray = surface[Mesh.ARRAY_CUSTOM0]
				_check(light.size() == 4 * surface[Mesh.ARRAY_VERTEX].size() and light.count(0) < light.size(),
					"Missing baked rock light")
		var start := g.global_position
		_check(g.is_grounded() and Vector2(start.x, start.z).distance_to(ramp.start) < 1.0, "Unsafe ramp start")
		# Normal thrust only. The real slope must convert some forward
		# velocity to lift, then carry the board to the opposite rock.
		var airborne := false
		var landed := false
		Input.action_press("move_forward")
		for tick in 540:
			await physics_frame
			if g.is_run_ended():
				break
			var p := g.global_position
			if not airborne and g._over_gap:
				airborne = true
				_check(p.y > start.y + 2.0 and g.velocity.y > 0.5, "No uphill launch at %s" % ramp.lip)
			elif airborne and g.is_grounded():
				landed = (Vector2(p.x, p.z) - ramp.lip).dot(direction) > ramp.slab.inset
				break
		Input.action_release("move_forward")
		_check(landed, "Missed ramp landing at %s" % ramp.lip)
	_check(spans > 0, "No collapsed bridges on this crossing")


func _cross(fast: bool) -> void:
	_press(KEY_R)
	await _wait_for_load()
	var g := _course.glider
	var finish: float = _course.towers.back().position.x
	var jumps := 0
	var peak := 0.0
	Input.action_press("move_forward")
	for tick in 8000:
		await physics_frame
		var p := g.global_position
		if p.x < finish or g.is_run_ended():
			break
		# Aim at a point on the route and use ordinary steering and a single
		# tap near the lip. No boost, teleportation or changes to velocity.
		var aim := atan2(-32.0, _terrain.plan.route_z(-p.x + 32.0, fast) - p.z)
		var turn := angle_difference(aim, g.get_yaw()) * 2.65 + g.get_yaw_velocity() * 0.18
		Input.action_press("steer_right", clampf(turn, 0.0, 1.0))
		Input.action_press("steer_left", clampf(-turn, 0.0, 1.0))
		peak = maxf(peak, g.velocity.y)
		if Input.is_action_pressed("jump"):
			Input.action_release("jump")
		elif g.is_grounded() and _terrain.region_at(p) > 0.5:
			var ahead := p + Vector3(g.velocity.x, 0, g.velocity.z).normalized() * 5.5
			if _terrain.lip_height(ahead.x, ahead.z) - _terrain.sample_height(ahead.x, ahead.z) > Terrain.OPEN_DROP:
				Input.action_press("jump")
				jumps += 1
	for action in ["move_forward", "steer_left", "steer_right", "jump"]:
		Input.action_release(action)
	print(_terrain.world_seed, "  ", "leaps" if fast else "shelves", "  ", jumps, " jumps  ", g.global_position.round())
	_check(g.global_position.x < finish and not g.is_run_ended(), "Did not reach the third tower")
	_check(jumps == _terrain.plan.jump_count(fast) and peak < 25.0, "Unexpected jump count or launch")
