extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_badlands_combat.gd
const SCENE := preload("res://scenes/test/badlands_combat_test.tscn")
const Trial := preload("res://scripts/test/badlands_combat_run.gd")
const Cliffs := preload("res://scripts/test/badlands_cliff_rocks.gd")

var trial: Trial
var failed := false
var regional_models := {}


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failed = true


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	root.push_input(event)


func _matches_surface(mesh: ArrayMesh, collision: PackedVector3Array, profile := 0) -> bool:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if profile:
		var folded: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		if folded.size() != vertices.size():
			return false
		for i in vertices.size():
			if (profile & (1 if vertices[i].x < 0.0 else 2)) != 0:
				vertices[i].y = folded[i].x
				vertices[i].z = folded[i].y
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if indices.size() != collision.size():
		return false
	for i in indices.size():
		if vertices[indices[i]] != collision[i]:
			return false
	return true


# Each checkpoint should lead through the same region, even when entered
# via a shortcut. Check the actual streamed batches, including transitions.
func _check_region(level: int) -> void:
	var terrain := trial.terrain
	var expected: int = [0, 0, 1, 1, 2, 2, 3, 4][level - 1]
	var board := trial._get_glider().global_position
	_check(terrain.course.region_at(Vector2(board.x, board.z)) == expected, "Wrong Badlands region at tower %d" % level)
	_check(trial.tips.text.begins_with(Trial.Terrain.Field.REGION_NAMES[expected]),
			"Stale region label at tower %d" % level)
	var found := false
	for key: Vector2i in terrain._active_chunks:
		var center := (Vector2(key) + Vector2(0.5, 0.5)) * ChunkBuilder.CHUNK_SIZE
		var lo := terrain.course.region_at(center, 0.999999)
		var hi := terrain.course.region_at(center, 0.0)
		for child in terrain._active_chunks[key].get_children():
			if not child is MultiMeshInstance3D or not child.name.begins_with("Formation_"):
				continue
			var id := int(child.name.get_slice("_", 1))
			var index := id - Trial.Terrain.CliffRocks.FIRST_REGIONAL
			if index < 0:
				continue
			var region := index / Trial.Terrain.CliffRocks.REGIONAL_SLOTS.size()
			_check(region >= lo and region <= hi, "Misplaced regional formation %d at %s" % [id, key])
			regional_models[id] = true
			found = found or region == expected
	_check(found, "No regional landmarks at tower %d" % level)


func _check_receivers(level: int) -> void:
	var terrain := trial.terrain
	var board := trial._get_glider()
	var coat := board.get_node("SandAccumulation") as GliderPlayer.GliderSandScript
	var light := terrain.sample_rider_bounce(board.global_position, board.get_smoothed_clearance())
	coat.update_bounce()
	_check(light.x > 0.0, "No reflected light at checkpoint %d" % level)
	for mat in [coat._gear[0], coat._motion.jacket, coat._motion.hair, coat._sail[0], coat._sail_motion.material]:
		_check(mat.get_shader_parameter(&"sandstone_bounce") == light, "Rider or sail missed regional light")
	var sampler := terrain.get_node("EnemyBounce") as Trial.Terrain.EnemyLight
	var lit := 0
	for unit in sampler._receivers:
		var receiver := sampler._receivers[unit]
		if unit.is_queued_for_deletion() or receiver.originals.is_empty():
			continue
		lit += 1
		for mesh in receiver.originals:
			_check(mesh.get_instance_shader_parameter(&"sandstone_bounce") == receiver.light,
					"Missing regional light on " + unit.name)
	_check(lit > 0, "No enemies picked up light at checkpoint %d" % level)


func _check_minerals(daylight: Vector3) -> void:
	var terrain := trial.terrain
	var course := terrain.course
	var minerals := PackedVector3Array(Trial.Terrain.Indirect.MINERALS)
	for mat: ShaderMaterial in [terrain._surface, terrain._rock_material]:
		_check(mat.get_shader_parameter(&"badlands_minerals") == minerals, "Different mineral reflectance on rocks")
	for i in 5:
		# Towers can be inside a transition. Test unblended pigment at the
		# centre of each region, then test the mix at the cut itself.
		var start := course.region_edges[i - 1] if i > 0 else 0.0
		var end := course.region_edges[i] if i < 4 else course.length_m
		var p := Vector3(-0.5 * (start + end), 0.0, 0.0)
		var open := terrain.sample_rider_bounce(p, GliderPhysics.BASE_HEIGHT)
		var rgb := Vector3(open.x, open.y, open.z)
		_check(rgb.normalized().is_equal_approx((daylight * minerals[i]).normalized()), "Incorrect regional tint %d" % i)
		_check(terrain.sample_rider_bounce(p + Vector3.UP * 9.0, 9.0).x < open.x and
				terrain.sample_rider_bounce(p + Vector3.UP * 20.0, 20.0) == Vector4.ZERO, "Bounce persisted at altitude")
		if i > 0:
			# Cancel the lateral wave to sit exactly halfway across this cut.
			var x := -course.region_edges[i - 1]
			var weights := course.region_weights(Vector2(x, x * 0.0012 / 0.0068))
			var mix_color := terrain._indirect.reflected_light(weights, 0.0)
			_check(mix_color.is_equal_approx(minerals[i - 1].lerp(minerals[i], 0.5) * daylight),
					"Hard cut across mineral boundary %d" % i)
	var plum := terrain._indirect.reflected_light(Vector4(0, 0, 1, 0), 1.0)
	_check(plum.z > plum.y and plum.x < minerals[3].x * daylight.x, "Missing violet shelter in Painted Steps")


func _check_light() -> void:
	var terrain := trial.terrain
	var rocks := terrain._rocks as Trial.Terrain.CliffRocks
	for id in rocks.MODELS.size():
		var source := rocks.MODELS[id]
		var mesh := rocks._meshes[id]
		var lit := mesh.surface_get_arrays(0)
		var original := source.surface_get_arrays(0)
		for channel in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_COLOR]:
			_check(lit[channel] == original[channel], "Bake changed rock %d channel %d" % [id, channel])
		_check(mesh._get_surfaces()[0].lods == source._get_surfaces()[0].lods, "Lost rock LOD %d" % id)
		var size := source.surface_get_array_len(0) * 4
		var light: PackedByteArray = lit[Mesh.ARRAY_CUSTOM0]
		_check(light.size() == size and light.has(255), "Missing transfer on rock %d" % id)
		if rocks.is_wall(id):
			var folded: PackedByteArray = lit[Mesh.ARRAY_CUSTOM1]
			_check(folded.size() == size and folded != light, "Lost tucked lighting on wall %d" % id)
	for family in terrain._panels.size():
		var strip: PackedColorArray = terrain.LIGHT.courses[family]
		var rows := Trial.Terrain.CliffBeds.ROWS
		_check(strip.size() == terrain._panels[family].size() and strip.slice(0, rows) == strip.slice(-rows),
				"Open seam in fitted cliff lighting")
	var clock := trial.get_node("../DayNightCycle") as DayNightCycle
	var saved := clock.time_normalized
	var end := clock.get_day_fraction()
	var sampler := terrain.get_node("EnemyBounce") as Trial.Terrain.EnemyLight
	var board := trial._get_glider()
	var coat := board.get_node("SandAccumulation") as GliderPlayer.GliderSandScript
	for phase: float in [0.04, 0.5, 0.96, 1.025, 1.5]:
		clock.time_normalized = end * phase if phase <= 1.0 else end + (1.0 - end) * (phase - 1.0)
		clock._apply_time_visuals()
		var palette: Basis = terrain._surface.get_shader_parameter(&"badlands_light")
		_check(palette == terrain._rock_material.get_shader_parameter(&"badlands_light"), "Lighting clocks disagree")
		if phase == 0.5:
			_check_minerals(palette.y)
		sampler._physics_process(0.0)
		coat.update_bounce()
		if phase >= 1.0:
			_check(coat._bounce == Vector4.ZERO and sampler._receivers.is_empty(), "Actors retained daylight at night")
		if phase < 1.0:
			_check(palette.y.x > 0.1 and palette.x.z > 0.0, "Missing sunlight or sky fill")
		elif phase < 1.06:
			_check(palette.y == Vector3.ZERO and palette.x.z > palette.x.x, "Warm light survived into blue hour")
		else:
			_check(palette.x == Vector3.ZERO and palette.y == Vector3.ZERO, "Glowing Badlands at night")
	clock.time_normalized = saved
	clock._apply_time_visuals()
	sampler._physics_process(0.0)
	coat.update_bounce()


func _check_cliff_seams() -> void:
	var terrain := trial.terrain
	var field := terrain._new_field() as Trial.Terrain.Field
	for boundary in [-20, -35]:
		for x: int in [boundary - 1, boundary]:
			var key := Vector2i(x, -1)
			var tile := terrain._build_ground(field, key)
			var grid: PackedVector3Array = tile.mesh_arrays[Mesh.ARRAY_VERTEX]
			field.cliff_grids[key] = grid
			var side: int = tile.verts_per_side
			var col := 0 if x == boundary else side - 1
			var worst := 0.0
			for row in side:
				var p := grid[row * side + col]
				var support := field.rock_support(Vector2(p.x, p.z), false)
				_check(absf(support - p.y) < 0.002, "Unloaded cliff support split at %s" % p)
				# The last triangle on a fractional grid also samples the seam.
				if row < side - 1:
					var q := Vector2(p.x + (0.5 if col == 0 else -0.5), p.z + 0.125)
					worst = maxf(worst, absf(field.rock_support(q, false) - field.rock_support(q)))
			_check(worst < 0.002, "Cliff support changed by %f m after loading %s" % [worst, key])


func _check_cliffs() -> void:
	_check_cliff_seams()
	var terrain := trial.terrain
	var rocks := terrain._rocks as Trial.Terrain.CliffRocks
	var original := Cliffs.new()
	for variant in Cliffs.VARIANTS:
		var id := Cliffs.FIRST + variant
		var box := rocks.footprints[variant]
		var old := original.footprints[variant]
		_check(box.position.x >= old.position.x and box.position.z >= old.position.z
			and box.end.x <= old.end.x and box.end.z <= old.end.z,
			"Cliff %d extends outside the placement footprint" % variant)
		_check(rocks._meshes[id].surface_get_array_index_len(0) > original._meshes[id].surface_get_array_index_len(0),
			"Cliff %d missing the detailed rock layers" % variant)
	var slots := rocks.REGIONAL_SLOTS.size()
	_check(rocks.MODELS.size() == rocks.FIRST_REGIONAL + Trial.Terrain.Field.REGION_NAMES.size() * slots,
		"Expected one set of formations per region")
	for id in range(rocks.FIRST_REGIONAL, rocks.MODELS.size()):
		var box := rocks.boxes[id]
		var source := rocks.boxes[rocks.REGIONAL_SLOTS[(id - rocks.FIRST_REGIONAL) % slots]]
		for axis in [Vector3.AXIS_X, Vector3.AXIS_Z]:
			_check(box.position[axis] * rocks.REGIONAL_FIT >= source.position[axis] and
					box.end[axis] * rocks.REGIONAL_FIT <= source.end[axis],
					"Regional rock %d exceeds original footprint" % id)
	for id in Trial.Terrain.CliffRocks.MODELS.size():
		var solid := id != Trial.Terrain.CliffRocks.TALUS and (id < Cliffs.RUBBLE or id >= Cliffs.FIN)
		_check(rocks.shapes.has(id) == solid, "Unexpected collision policy for rock %d" % id)
		if solid:
			var mesh := rocks._meshes[id]
			_check(_matches_surface(mesh, rocks.shapes[id].get_faces()), "Mismatched collision for rock %d" % id)
			if Trial.Terrain.CliffRocks.is_wall(id):
				var depths := rocks.wall_depths[id]
				var samples := Trial.Terrain.CliffBeds.Wall.WIDTH * Trial.Terrain.CliffBeds.Wall.HEIGHT
				_check(depths.size() == 2 * samples, "Missing wall depth maps on rock %d" % id)
				var face := Trial.Terrain.CliffBeds.Wall.new(Transform3D.IDENTITY, 0, depths)
				_check(face.project(Vector3(0.0, 0.4, 0.0), Vector2.DOWN) > 0.0,
						"Missing exposed surface at the centre of wall %d" % id)
				for profile in range(1, 4):
					var key := id + profile * rocks.MODELS.size()
					_check(_matches_surface(mesh, rocks.shapes[key].get_faces(), profile),
						"Mismatched folded collision %d on wall %d" % [profile, id])
			_check(not rocks._shadows[id].is_empty() and rocks._shadows[id].size() < mesh.surface_get_array_index_len(0),
				"Missing coarse silhouette for rock %d" % id)
	var material := terrain._rock_material
	for layer: ShaderMaterial in [material, terrain._surface]:
		_check(layer.get_shader_parameter("region_edges") == terrain.course.region_edges and
				layer.get_shader_parameter("region_radius") == Trial.Terrain.Field.BLEND_RADIUS,
				"Rock and sand transitions do not match the region plan")
	var variants := {}
	_check(material.get_shader_parameter("continuous_beds") and terrain._surface.get_shader_parameter("continuous_beds"),
		"Outcrops and terrain must use the same bedding planes")
	var phase: Variant = material.get_shader_parameter("mineral_phase")
	_check(phase is Vector2 and phase == terrain._surface.get_shader_parameter("mineral_phase"),
		"Mineral colors must line up across terrain and rock meshes")
	var rows := Trial.Terrain.CliffBeds.ROWS
	for panel in terrain._panels:
		_check(panel.size() >= 2 * rows and panel.size() % rows == 0, "Incomplete sandstone profile")
		_check(panel.slice(0, rows) == panel.slice(-rows), "Open seam in Blender sandstone strip")
		for sample in panel:
			_check(absf(sample.x) <= Trial.Terrain.CliffBeds.TOE + 0.0001,
				"Sandstone exceeds the reserved rock footprint")
	var found_beds := false
	var found_contact := false
	var found_sand := false
	var found_fan := false
	var found_climb := false
	var found_cut := false
	var cap_chunks := 0
	var unloaded := terrain._new_field() as Trial.Terrain.Field
	var surface := terrain._height_sampler as Trial.Terrain.Field
	var clearance := terrain._new_scatter() as Trial.Terrain.CourseScatter
	clearance._field = surface
	for key: Vector2i in terrain._active_chunks:
		var chunk: Node3D = terrain._active_chunks[key]
		var ground := chunk.get_child(0) as MeshInstance3D
		var stride := ChunkBuilder.verts_per_side_for_chunk(key.x)
		var count := stride * stride
		var grid: PackedVector3Array = terrain._height_sampler.cliff_grids[key]
		_check(grid.size() == count, "Cliff vertices leaked into the glider height grid")
		var arrays := ground.mesh.surface_get_arrays(0)
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var lighting: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
		_check(lighting.size() == vertices.size() * 4, "Missing ground lighting")
		for i in count:
			var offset := i * 4
			if lighting[offset] or lighting[offset + 1] or lighting[offset + 2]:
				if not found_contact:
					var p := Vector2(grid[i].x, grid[i].z)
					var strongest := maxi(lighting[offset], maxi(lighting[offset + 1], lighting[offset + 2]))
					_check(absf(terrain._ground_shelter(p, key) - strongest / 255.0) < 0.001,
							"Rider and ground disagree on formation cover")
				found_contact = true
				_check(i >= stride and i < count - stride and i % stride not in [0, stride - 1],
						"Formation shade leaked across a chunk seam")
			_check(lighting[offset + 3] == 0, "Ground misidentified as cliff")
		_check(vertices.slice(0, count) == grid, "Sandstone changed the riding surface")
		var masks: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		_check(masks.size() == vertices.size(), "Sediment and ramp masks must fit the final mesh")
		for i in count:
			found_sand = found_sand or colors[i].g > 0.1
			found_fan = found_fan or masks[i].x > 0.4
			found_climb = found_climb or masks[i].y > 0.6
			found_cut = found_cut or masks[i].y < -0.6
			if found_sand and found_fan and found_climb and found_cut:
				break
		# Reassemble the ordered batches, checking every triangle, even
		# after the last complete grid row where the fitted ledges start.
		var faces := PackedVector3Array()
		for node: CollisionShape3D in chunk.get_node("TerrainCollision").get_children():
			var batch := (node.shape as ConcavePolygonShape3D).get_faces()
			_check(batch.size() <= Trial.Terrain.COLLISION_BATCH, "Oversized terrain batch")
			faces.append_array(batch)
		if not _matches_surface(ground.mesh, faces):
			_check(false, "Rock or terrain mesh differs from the surface hit by the board")
			return
		# Check a cap triangle on each affected tile against the physics
		# shape, the board's probe and the support used by adjacent workers.
		for i in count:
			if colors[i].b < 0.9 or i % stride == stride - 1 or i / stride == stride - 1:
				continue
			var first := (i - i / stride) * 6
			var center := (vertices[i] + vertices[i + 1] + vertices[i + stride]) / 3.0
			_check(faces[first] == vertices[i] and faces[first + 1] == vertices[i + 1] \
					and faces[first + 2] == vertices[i + stride], "Cap collider mismatch at %s" % center)
			_check(absf(terrain.sample_height(center.x, center.z) - center.y) < 0.02,
					"Cap hover mismatch at %s" % center)
			_check(absf(unloaded.rock_support(Vector2(center.x, center.z)) - center.y) < 0.02,
					"Neighbouring cliff support mismatch at %s" % center)
			cap_chunks += 1
			break
		_check((vertices.size() - count) % rows == 0, "Partial sandstone column")
		var cell := surface.course.cell_at(Vector2(key) * ChunkBuilder.CHUNK_SIZE)
		if cell != null:
			for mesa in cell.mesas:
				for j in range(count, vertices.size()):
					var point := Vector2(vertices[j].x, vertices[j].z)
					if not mesa.clear_for_rock(point, 0.0):
						_check(false, "Cliff face inside the ramp corridor at %s" % point)
						return
		for i in range(count, vertices.size(), rows):
			found_beds = true
			_check((lighting[i * 4 + 3] > 0) == (colors[i].b > 0.5), "Mixed sand fan and ledge lighting")
			for p: Vector3 in [vertices[i], vertices[i + rows - 1]]:
				if p.y > surface.rock_support(Vector2(p.x, p.z)):
					_check(false, "Unseated sandstone layer at %s" % p)
					return
	_check(found_beds and found_sand, "Missing connecting rock faces or sand deposits")
	_check(found_contact, "No contact shadow beneath Badlands formations")
	_check(found_fan and found_climb and found_cut, "Missing rockfall fans, scoured climbs or jump faces")
	_check(cap_chunks > 0, "Missing fitted ridge caps")
	var fitted := false
	for chunk: Node3D in terrain._active_chunks.values():
		var body := chunk.get_node("TerrainCollision") as StaticBody3D
		var instances := {}
		for owner_id in body.get_shape_owners():
			if body.shape_owner_get_owner(owner_id) == body:
				var shape := body.shape_owner_get_shape(owner_id, 0)
				if not instances.has(shape):
					instances[shape] = []
				instances[shape].append(body.shape_owner_get_transform(owner_id))
		for child in chunk.get_children():
			if not child is MultiMeshInstance3D or not child.name.begins_with("Formation_"):
				continue
			var id := int(child.name.get_slice("_", 1))
			var formation := child as MultiMeshInstance3D
			var batch := formation.multimesh
			var mesh := batch.mesh
			_check(batch.instance_count > 0 and mesh.surface_get_material(0) == material,
				"Cliff batch lost the shared rock material")
			_check(variants.get(id, mesh) == mesh, "Cliff mesh rebuilt for each chunk")
			variants[id] = mesh
			if not rocks.shapes.has(id):
				continue
			var flags: PackedByteArray = formation.get_meta("shoulders", PackedByteArray())
			if Trial.Terrain.CliffRocks.is_wall(id):
				_check(flags.size() == batch.instance_count and batch.use_custom_data, "Missing shoulder data")
			for i in batch.instance_count:
				var profile := 0 if flags.is_empty() else flags[i]
				fitted = fitted or profile != 0
				var shape := rocks.shapes[id + profile * rocks.MODELS.size()]
				var transforms: Array = instances.get(shape, [])
				if transforms.is_empty():
					_check(false, "Missing collider at formation %d" % id)
					return
				var placement: Transform3D = transforms.pop_front()
				if transforms.is_empty():
					instances.erase(shape)
				# The headless renderer returns identity for every MultiMesh instance.
				# Physics retains the actual placements on both renderers.
				if DisplayServer.get_name() != "headless":
					_check(placement == batch.get_instance_transform(i), "Displaced rock collider %d" % id)
					if not flags.is_empty():
						var code := batch.get_instance_custom_data(i)
						_check(code.b == 0.5 and int(code.r) + 2 * int(code.g) == profile, "Wrong shoulder profile")
				if Trial.Terrain.CliffRocks.is_wall(id) or id >= Trial.Terrain.CliffRocks.FIRST_REGIONAL:
					_check(clearance._footprint_clear(rocks.boxes[id], placement, placement.basis.get_scale()),
							"Cliff %d overlaps a protected crossing at %s" % [id, placement.origin])
				if not rocks.roots.has(id):
					continue
				_check(not rocks.roots[id].is_empty(), "Missing buried vertices on formation %d" % id)
				for vertex: Vector3 in rocks.roots[id]:
					var p := placement * vertex
					# The outer edge can be over an unloaded tile. Interpolate
					# its triangle, as the placement pass does for that tile.
					if p.y > surface.rock_support(Vector2(p.x, p.z)):
						_check(false, "Exposed cliff base at %s" % p)
						return
		_check(instances.is_empty(), "Unexpected rock collision shapes left in chunk")
	_check(not variants.is_empty(), "No cliff formations in the combat window")
	_check(fitted, "No cliff shoulders adapted to the ground")
	for id: int in rocks.roots:
		if id < Trial.Terrain.CliffRocks.FIRST_REGIONAL:
			_check(variants.has(id), "Missing mesa formation %d in the combat window" % id)
	for channel: String in Trial.Terrain.SANDSTONE_TILES:
		_check(material.get_shader_parameter(channel) == Trial.Terrain.SANDSTONE_TILES[channel],
			"Missing cliff scan " + channel)


func _ready_for_combat() -> bool:
	for i in 3000:
		await process_frame
		if trial.loadout.is_open():
			trial.loadout._rifle_button.pressed.emit()
			trial.loadout._start_button.pressed.emit()
		if trial.startup_complete and not trial._loading and not paused:
			return true
		OS.delay_msec(3)
	push_error("Badlands failed to enter combat")
	quit(1)
	return false


func _run() -> void:
	var scene := SCENE.instantiate()
	root.add_child(scene)
	current_scene = scene
	trial = scene.get_node("SubViewport/Course/EonDirector")
	trial.enemies._rng.seed = 450
	var rig := trial.get_node("../PlayerRig") as PlayerRig
	var board := rig.get_glider()
	var health := rig.get_node("PlayerHealth") as PlayerHealth
	var hud := rig.get_node("GliderHUD") as GliderHUD
	var laser := rig.get_node("AutoLaser") as AutoLaser
	for level in range(1, 9):
		if level > 1:
			_press(KEY_1 + level - 1)
		if not await _ready_for_combat():
			return
		_check(trial.progress.current_level == level, "Wrong checkpoint %d" % level)
		_check(trial.towers.size() == 8 and trial.is_run_active(), "Course did not start")
		_check(not board.freeze and not board.is_run_ended(), "Glider inactive")
		_check(trial.terrain._active_chunks.size() <= 60, "Old chunks still resident")
		_check(trial.enemies._active.is_empty() and trial.enemies._active_drones.is_empty(),
			"Enemies carried over from previous checkpoint")
		_check(laser._beams.is_empty(), "Laser carried over from previous checkpoint")
		for child in trial.get_parent().get_children():
			if child is DroneRocket or child is DroneMgRound or child is DroneLaserBlast \
					or child is RifleBullet or child is RocketMissile or child is ShotgunPellet:
				_check(false, "Projectile carried over from previous checkpoint")
		if level == 1:
			Input.action_press("move_forward")
		for tick in 315:
			await physics_frame
		Input.action_release("move_forward")
		_check_region(level)
		_check_receivers(level)
		var crawlers := 0
		var leapers := 0
		var chargers := 0
		for unit in trial.enemies.get_children():
			if unit.is_in_group(&"leaper_pill"):
				leapers += 1
			elif unit.is_in_group(&"charger_pill"):
				chargers += 1
			elif unit is SwarmPill and not unit.is_in_group(&"combat_drone"):
				crawlers += 1
		var drones := trial.enemies._drones_spawned_in_level
		print("Tower ", level, "  crawlers ", crawlers, "  leapers ", leapers,
			"  chargers ", chargers, "  drones launched ", drones)
		_check(crawlers > 0 and (leapers > 0) == (level >= 2), "Crawler or leaper schedule")
		_check((chargers > 0) == (level >= 4), "Charger schedule")
		_check(drones <= CombatDrone.drone_cap_for_level(level), "Drone cap")
		_check(hud._bonus_radar_phase == GliderHUD.RADAR_IDLE, "Phantom bonus tower")
		if level == 1:
			_check(trial.stats.kills_for(&"rifle") > 0, "Rifle failed to kill a crawler")
			health.take_damage(health.current)
			for i in 180:
				await physics_frame
			_check(trial.awaiting_death_choice, "Missing death screen")
			trial.request_try_again()
			if not await _ready_for_combat():
				return
			_check(health.current == health.get_max() and not board.is_run_ended(), "Retry failed")
		elif level == 4:
			_check_light()
			_check_cliffs()
			_press(KEY_L)
			_check(trial.upgrades.owned_weapon_count() == 4, "Combat loadout failed")
		elif level == 8:
			_check(drones > 0, "No drones in the late game")

	# Region-specific landmarks occur in separate windows along the course.
	for id in range(Trial.Terrain.CliffRocks.FIRST_REGIONAL, Trial.Terrain.CliffRocks.MODELS.size()):
		_check(regional_models.has(id), "Missing regional formation %d across all towers" % id)
	print("Regional formations across eight towers: ", regional_models.size())
	# Cross the real encounter trigger and make sure a retry removes the boss.
	board.teleport_to(Vector3(-13850, 14, 0), PlayerRig.SPAWN_YAW_WEST)
	board.reset_for_respawn()
	for i in 100:
		await physics_frame
	_check(trial.boss.has_living_boss(), "Sun Eater did not emerge")
	_press(KEY_R)
	if not await _ready_for_combat():
		return
	_check(not trial.boss.has_living_boss() and trial.progress.current_level == 8, "Boss retry failed")
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Badlands audio survived teardown")
	if not failed:
		print("Badlands combat verification passed.")
	quit(1 if failed else 0)
