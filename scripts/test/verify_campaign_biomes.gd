extends SceneTree

## Godot editor binary, --headless --fixed-fps 60. Append -- --boost for faster crossings.
const Main := preload("res://scenes/main.tscn")
const Terrain := preload("res://scripts/terrain/campaign_terrain.gd")
const Board := preload("res://scripts/player/campaign_glider.gd")
const Preview := preload("res://scripts/test/campaign_preview.gd")
const Effects := preload("res://scripts/world/campaign_biome_effects.gd")
const Spec := Terrain.World.Spec
const Biome := Spec.Biome
const AudioTeardown := preload("res://scripts/test/audio_teardown.gd")
var failed := false
var ground: Terrain
var board: Board
var preview: Preview
var wind: WindStreaks


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _check_stream_rows() -> void:
	var region := Terrain.Ground.new()
	region._mesh_ready_queue.append({"chunk_key": Vector2i(3, 0)})
	_check(not region._defer_outer_strip(1, false), "Initial mesh should not wait")
	_check(not region._defer_outer_strip(1, false), "A spare frame should upload the strip")
	_check(region._defer_outer_strip(2, false), "Distant upload shared a busy physics frame")
	_check(not region._defer_outer_strip(3, false), "Distant mesh waited twice at 60 Hz")
	region._defer_outer_strip(3, false)
	region._collision_pending.append({"key": Vector2i(-1, 1)})
	_check(not region._defer_outer_strip(4, false), "Deferred nearby collision")
	region._collision_pending.clear()
	region._defer_outer_strip(4, false)
	_check(not region._defer_outer_strip(5, true), "Paused checkpoint deferred terrain")
	region.free()
	var terrain := Terrain.new()
	for z: float in [-0.1, 0.2, -0.25, -Terrain.ROW_MARGIN_M]:
		_check(terrain._stream_center(Vector3(-9, 0, z)) == Vector2i(-1, 0),
				"Steering near the centerline moved the streamed row")
	_check(terrain._stream_center(Vector3(-9, 0, -Terrain.ROW_MARGIN_M - 1.0)).y == -1,
			"Driving beyond the buffer failed to stream the next row")
	var p := Vector3(-513, 0, 0.1)
	_check(terrain._stream_center(p) == Vector2i(-3, -1) and terrain._world_to_chunk(p) == Vector2i(-3, 0),
			"Lateral hysteresis leaked into the forward window or physical tile")
	for z: float in [1350.0, -1450.0, 0.0]:
		p.z = z
		_check(terrain._stream_center(p) == terrain._world_to_chunk(p), "Checkpoint kept a stale row")
	terrain.free()
	var canyon := Terrain.Canyons.new()
	canyon._wall_eye = Vector2(192, 0)
	_check(canyon._walls_visible(Vector2i(-2, 0)), "Visible ledges culled before the fade")
	_check(not canyon._walls_visible(Vector2i(-2, 2)), "Fully retracted corner walls still submitted")
	canyon.free()


func _check_recipe() -> void:
	var edited := Terrain.Recipe.new()
	edited.itinerary = [Spec.new(Biome.DUNES, 1), Spec.new(Biome.CANYONS, 2),
		Spec.new(Biome.SALT_FLATS, 3), Spec.new(Biome.CANYONS, 4)]
	var alternate := edited.build(817)
	_check(alternate != null and alternate.for_tower(11).biome == Biome.DUNES, "Unassigned towers")
	_check(edited.itinerary.size() == 4, "Building the route mutated the resource")
	_check(alternate.for_tower(3).seed_value != alternate.for_tower(7).seed_value, "Repeat visit seed")
	edited.itinerary[0].tower_count = 40
	_check(edited.build(817) == null, "Overflowing recipe accepted")
	var start := 0.0
	for visit in alternate.stretches:
		var finish := Terrain.Band.boundary_after(visit)
		var band := Terrain.Band.new(visit, start, finish)
		for leg in band.layout.legs:
			_check(is_equal_approx(leg.end_m + band.anchor_m, alternate.tower_distances[leg.tower - 1]),
				"Rebasing changed tower %d" % leg.tower)
		start = finish


# This campaign used to generate a single crossing for the four approaches
# to 03–06. Check its rebased layout, including the shorter entry from Dunes.
func _check_short_fractures() -> void:
	var plan := preload("res://resources/campaign_biomes.tres").build(1633976183)
	var visit := plan.for_tower(3)
	_check(visit.biome == Biome.FRACTURED_WASTELAND and visit.legs.size() == 4, "Changed Fractures test seed")
	if failed:
		return
	var band := Terrain.Band.new(visit, Terrain.Band.boundary_after(plan.for_tower(2)),
			Terrain.Band.boundary_after(visit))
	var layout := band.layout
	var course := Terrain.Fractures.Course.new(layout.seed_value, layout.tower_offsets(), layout)
	_check_fractures(layout, course)


func _check_fractures(visit: Terrain.World.Route.Stretch, course: Terrain.Fractures.Course) -> void:
	var field := Terrain.Fractures.CourseField.new(visit.seed_value, course)
	var previous_end := 0.0
	_check(course.platforms.size() == course.crossings.size() + 1, "Missing combat shelf")
	for crossing in course.crossings:
		_check(crossing.center - crossing.radius >= previous_end - 0.01, "Overlapping fracture shores")
		previous_end = crossing.center + crossing.radius
		_check(visit.regions.order.has(crossing.region), "Omitted crossing reappeared")
		for fork in crossing.forks:
			_check(fork.rideable() and fork.extent < crossing.radius, "Unsafe fracture fork")
		_check(crossing.ramps.size() >= 4, "Missing jump route")
		for ramp in crossing.ramps:
			_check(not ramp.slab.joined.has(ramp.target), "Filled fracture jump")
			var gap := ramp.lip.lerp(ramp.target, 0.12)
			var weight := field.badlands_weight(gap.x, gap.y)
			_check(field.excavation(Vector3(gap.x, 0, gap.y), weight) == field.CHASM_DEPTH, "Buried launch gap")
	for leg in visit.legs:
		var crossing := course.crossing((leg.start_m + leg.end_m) * 0.5)
		_check(crossing.center - crossing.radius >= leg.start_m - 0.01
				and crossing.center + crossing.radius <= leg.end_m + 0.01,
				"No complete crossing before Tower %d" % leg.tower)
		for dx in range(0, int(Terrain.World.Route.TOWER_DEPARTURE_M) + 1, 5):
			var p := Vector3(-leg.end_m - dx, 0, 0)
			_check(field.excavation(p, field.badlands_weight(p.x, p.z)) == 0, "Unsafe tower departure")


func _check_towers(spawner: Node) -> void:
	var count := 0
	for tower: UpgradeTower in spawner.get_children():
		if tower.is_home:
			continue
		var x := tower.global_position.x
		if tower.is_bonus:
			_check(tower.global_position.y > -30, "Bonus tower in a chasm")
			continue
		var number := tower.tower_index
		count += 1
		var visit := ground.plan.for_tower(number)
		var region := ground.region_at_x(x)
		_check(is_equal_approx(-x, ground.plan.tower_distances[number - 1]), "Tower moved %d" % number)
		if visit.biome == Biome.DUNES:
			_check(region == null, "Dunes tower in another region")
		else:
			_check(region != null and region.world_stretch.biome == visit.biome, "Wrong terrain at tower %d" % number)
			_check(is_zero_approx(tower.position.z), "Missed planned tower pad %d" % number)
	_check(count == Terrain.World.Schedule.SEGMENT_COUNT, "Missing campaign towers")
	# Check both sides even when this seed didn't roll an optional encounter.
	for region in ground.regions:
		var start := -region.position.x
		_check_geography(region)
		for leg in region.world_stretch.legs:
			for side: int in [1, -1]:
				var p := Vector3(-start - (leg.start_m + leg.end_m) * 0.5, 0, side * 1300.0)
				var site: Vector3 = spawner._bonus_site(p, ground)
				var local := site - region.position
				if region is Terrain.Fractures:
					_check(region.region_at(local) <= 0.55, "No permanent shore under bonus tower")
				if region is Terrain.Canyons:
					_check(region.plan.bank_distance(-local.x, local.z) < -10, "Bonus tower on cliff")


func _check_geography(region: Terrain.Ground) -> void:
	var visit := region.world_stretch
	var geography := visit.regions
	if region is Terrain.Salt or region is Terrain.Badlands:
		_check(region._surface.get_shader_parameter("region_order") == geography.targets,
			"Ground palette out of sequence at %s" % region.name)
		for id in geography.order:
			var span := geography.span(id, visit.length_m)
			var mid := (span.x + span.y) * 0.5
			if region is Terrain.Salt:
				_check(region.plan.region(mid) == Terrain.Salt.Plan.REGIONS[id], "Salt region misplaced")
			else:
				_check(region.course.region_at(Vector2(-mid, 0)) == id, "Badlands region misplaced")
	elif region is Terrain.Canyons:
		var order := []
		for reach in region.plan.reaches:
			# Preview occupies zero in the standalone canyon enum.
			var id := int(reach.region) - 1
			if order.is_empty() or order[-1] != id:
				order.append(id)
		if region.plan.reaches.size() >= geography.order.size():
			_check(order == geography.order, "Canyon sections ignore regional order")
	elif region is Terrain.Fractures:
		_check_fractures(visit, region.course)


func _check_dune_palette(key: Vector2i) -> void:
	var chunk := ground.chunk_at(key)
	if not chunk:
		_check(false, "Missing campaign dunes at %s" % key)
		return
	var mesh := chunk.get_child(0) as MeshInstance3D
	var sand := mesh.material_override as ShaderMaterial
	if not sand or sand.shader != preload("res://shaders/test/dunes.gdshader"):
		_check(false, "Campaign dunes lost the shared surface")
		return
	var tint: Color = sand.get_shader_parameter("sand_tint")
	var horizon := ground._distant_dunes.material_override as ShaderMaterial
	_check(tint.is_equal_approx(Color(1.04, 0.845, 0.705)), "Dunes lost the 50/50 blend")
	_check(tint.is_equal_approx(horizon.get_shader_parameter("sand_tint")), "Dune horizon tint mismatch")
	_check(not sand.get_shader_parameter("bank_weights"), "Campaign slopes used F6 bank masks")


func _run() -> void:
	_check_stream_rows()
	_check_recipe()
	_check_short_fractures()
	var main := Main.instantiate()
	root.add_child(main)
	current_scene = main
	var world := main.get_node("SubViewport/GameWorld")
	var env: Environment = world.get_node("WorldEnvironment").environment
	var source := preload("res://assets/environment/game_world_env.tres")
	_check(env != source and env.ssao_enabled and not env.ssil_enabled and not env.ssr_enabled,
			"Campaign should keep contact shading without the two screen-space lighting passes")
	_check(source.ssil_enabled and source.ssr_enabled, "Campaign changed the shared menu lighting")
	wind = world.get_node("WindStreaks")
	ground = world.get_node("TerrainManager")
	board = world.get_node("PlayerRig/Glider")
	preview = world.get_node("CampaignPreview")
	var menu := world.get_node("WeaponSelectMenu")
	var deadline := Time.get_ticks_msec() + 30000
	while not preview.director.startup_complete or ground.spawn_progress() < 1.0:
		if Time.get_ticks_msec() >= deadline:
			_check(false, "Main scene startup timed out")
			break
		await process_frame
		OS.delay_msec(3)
	menu._on_weapon_pressed(menu.FAMILIES[0])
	menu._on_start_pressed()
	for frame in 5:
		await process_frame
	_check(get_nodes_in_group("terrain_manager") == [ground], "Multiple campaign terrain owners")
	_check(ground.regions.size() == 8 and ground.transitions.size() == 9, "Expected two complete biome rotations")
	_check_dune_palette(ground._world_to_chunk(board.global_position))
	_check_towers(world.get_node("OutpostSpawner"))
	_check_crossing_fog()
	# Isolate the drive from knockback. Leave the player's actual hover, collision,
	# loadout, level progression, camera and terrain streaming running.
	preview.stream.process_mode = Node.PROCESS_MODE_DISABLED
	var health := get_first_node_in_group("player_health") as PlayerHealth
	health.invulnerable = true
	var seed_value := ground.world_seed
	var weapons := (world.get_node("RunUpgradeState") as RunUpgradeState).owned_weapon_ids()
	for index in ground.transitions.size():
		await _drive_across(index)
		_check(current_scene == main and board == preview.rig.get_glider(), "Recreated the player or world")
		_check(ground.world_seed == seed_value and preview.director.is_run_active(), "Lost campaign run")
		_check(weapons == world.get_node("RunUpgradeState").owned_weapon_ids(), "Lost loadout")
		if failed:
			break
	if not failed:
		_check_weather(world.get_node("BiomeEffects"))
		_check_horizon(world.get_node("BiomeEffects"))
	_check(await AudioTeardown.new().unload_scene(self), "Campaign audio teardown")
	print("Campaign transitions ", "failed" if failed else "passed")
	quit(1 if failed else 0)


func _drive_across(index: int) -> void:
	var west := ground.transitions[index]
	var key := InputEventKey.new()
	key.keycode = KEY_1 + index
	key.physical_keycode = key.keycode
	key.pressed = true
	key.ctrl_pressed = true
	root.push_input(key)
	while preview.loading:
		await process_frame
		OS.delay_msec(3)
	_check(preview.director.preview_run and ground.spawn_progress() == 1.0, "Editor shortcut did not stream the approach")
	_check(absf(board.global_position.x + west - Preview.APPROACH_M) < 1.0, "Wrong approach position")
	if failed:
		return
	var before := ground.region_at_x(board.global_position.x)
	var boosting := OS.get_cmdline_user_args().has("--boost")
	if boosting:
		# Preview jumps preserve the previous crossing's battery state.
		board._charge = Board.CHARGE_MAX
		board._overheat_timer = 0.0
		board.set_boost_unlocked(true)
	Input.action_press("move_forward")
	var speed := INF
	var max_vertical := 0.0
	for frame in 960:
		await process_frame
		var here := ground.chunk_at(ground._world_to_chunk(board.global_position))
		if not here or here.get_meta("collision_pending", true):
			_check(false, "Incomplete collision under the rider at %s" % board.global_position)
			break
		var remaining := west + board.global_position.x
		if boosting and remaining < 105.0 and not Input.is_action_pressed("boost"):
			Input.action_press("boost")
		if absf(remaining) < 15.0:
			if boosting and not board._was_boost_active:
				_check(false, "Boost ended before crossing at %d m" % west)
				break
			speed = minf(speed, board.get_horizontal_speed())
			max_vertical = maxf(max_vertical, absf(board.linear_velocity.y))
		if remaining < -35.0 or board.is_run_ended() or paused:
			break
	Input.action_release("move_forward")
	if boosting:
		Input.action_release("boost")
	var after := ground.region_at_x(board.global_position.x)
	_check(after != before and board._region == after, "Failed to cross at %d m" % west)
	_check(board.get_collision_mask_value(1) == (after != null), "Incorrect terrain collision mask")
	_check(not paused and not board.is_run_ended() and is_finite(speed) and speed > 8 and max_vertical < 6,
		"Lost momentum or launched at %d m" % west)
	_check(ground.spawn_progress() == 1.0, "Missing nearby colliders at %d m" % west)
	for region in [before, after]:
		if region is Terrain.Canyons:
			_check(region._resident.get_area() <= 25 and region._active_chunks.size() <= 25,
					"Canyon exceeds the five-by-five playable window")
			_check(region._resident.get_center().y == ground._stream_row,
					"Canyon discarded the campaign's buffered row")
	var east := Vector2i(roundi(-west / Terrain.CHUNK_SIZE), 0)
	if before is Terrain.Badlands or after is Terrain.Badlands:
		_check_badlands_corner(east.x + (1 if before is Terrain.Badlands else -1))
	if before is Terrain.Fractures or after is Terrain.Fractures:
		var fog := ground.get_world_3d().environment
		var faults := before if before is Terrain.Fractures else after
		var haze: Color = faults._surface.get_shader_parameter("atmosphere")
		_check(is_zero_approx(fog.fog_aerial_perspective)
			and haze.is_equal_approx(Color(fog.fog_light_color, fog.fog_density)),
			"Fault haze disagrees with the adjacent terrain at %d m" % west)
	var sources := {}
	for cell in ground.dune_crests:
		var points := ground.dune_crests[cell]
		_check(ground.chunk_at(cell) != null, "Retired chunk still emits windblown dust")
		_check(points.size() <= ChunkBuilder.CRESTS_PER_SIDE ** 2, "Plume batch budget exceeded")
		for p in points:
			_check(ground._world_to_chunk(p) == cell, "Plume anchored in the wrong grid")
			sources[ground.region_at_x(p.x)] = true
	_check(sources.has(before) and sources.has(after), "Missing crest plumes at %d m" % west)
	_check(wind._plumes.multimesh.visible_instance_count > 0, "No streamed plumes")
	for col in [east, east + Vector2i.LEFT]:
		var chunk := ground.chunk_at(col)
		if not chunk:
			_check(false, "Missing boundary chunk %s" % col)
			continue
		if not ground.region_at_x((col.x + 0.5) * Terrain.CHUNK_SIZE):
			_check_dune_palette(col)
		var mesh := chunk.get_child(0) as MeshInstance3D
		var edge := ground.crossings[index]
		var params: Vector4 = mesh.get_instance_shader_parameter("crossing")
		_check(params.is_equal_approx(edge.parameters()), "Mismatched deposits at %s" % col)
		var surface := mesh.material_override as ShaderMaterial
		for param in ["sand_tint", "sand", "ripples", "sand_noise", "wind_offset", "bedrock", "drift_salt", "drift_gravel", "drift_rock"]:
			var value: Variant = surface.get_shader_parameter(param)
			_check(value != null and value == ground._dune_material.get_shader_parameter(param),
				"Different crossing material %s at %s" % [param, col])
		var vertices: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var edge_count := 0
		var error := 0.0
		for vertex in vertices:
			var p := mesh.to_global(vertex)
			if absf(p.x + west) < 0.01:
				edge_count += 1
				error = maxf(error, absf(p.y - edge.height(p.x, p.z)))
		_check(edge_count >= 65 and error < 0.001, "Cracked edge at %s" % col)
	print("Crossed %d m, minimum speed %.1f m/s, peak vertical speed %.2f m/s" % [west, speed, max_vertical])


func _check_crossing_fog() -> void:
	var fog := ground.get_world_3d().environment
	var original := fog.fog_aerial_perspective
	for edge in ground.crossings:
		if edge.source != Biome.FRACTURED_WASTELAND and edge.target != Biome.FRACTURED_WASTELAND:
			continue
		for side in [-1.0, 1.0]:
			ground._sync_crossing_fog(edge.x + side * Terrain.CHUNK_SIZE)
			_check(is_zero_approx(fog.fog_aerial_perspective), "Sky tint on one side of a fault crossing")
			ground._sync_crossing_fog(0.0)
			_check(is_equal_approx(fog.fog_aerial_perspective, original), "Leaked fault fog after teleport")


# Each worker used to shade its own quadrant of the same four-tile corner.
func _check_badlands_corner(column: int) -> void:
	var reference := Vector3.ZERO
	for x: int in [column - 1, column]:
		for z: int in [-1, 0]:
			var key := Vector2i(x, z)
			var chunk := ground.chunk_at(key)
			if not chunk:
				_check(false, "Missing Badlands tile %s" % key)
				continue
			var local_x := x - roundi(chunk.get_parent().position.x / Terrain.CHUNK_SIZE)
			var side := ChunkBuilder.verts_per_side_for_chunk(local_x)
			var i := (side - 1 if x < column else 0) + (side * (side - 1) if z == -1 else 0)
			var mesh := chunk.get_child(0) as MeshInstance3D
			var normal: Vector3 = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL][i]
			if reference == Vector3.ZERO:
				reference = normal
			_check(normal.dot(reference) > 0.99999, "Split Badlands lighting at %s" % key)


func _check_horizon(effects: Effects) -> void:
	# Changing biome at a fixed time must also refresh the last rows of
	# sand. Changing just the clock must clear the warm veil at night.
	var dunes := ground._distant_dunes
	var clock := effects.clock
	var saved_time := clock.time_normalized
	var saved_position := board.global_position
	var noon := clock.get_day_fraction() * 0.5
	for candidate in ground.regions:
		var region := candidate as Terrain.Fractures
		if not region:
			continue
		var middle := region.position.x - region.world_stretch.length_m * 0.5
		for sample: Vector2 in [Vector2(middle, noon), Vector2(middle, noon + 0.5),
				Vector2(middle, noon), Vector2(0.0, noon)]:
			board.global_position.x = sample.x
			effects._process(0.0)
			clock.time_normalized = sample.y
			clock._apply_time_visuals()
			dunes._sync_atmosphere()
			var visible := region.update_ranges(board.global_position - region.position, dunes)
			_check(visible or sample.x == 0.0, "No mountain ranges inside the fault basin")
			var haze: Color = dunes._material.get_shader_parameter(&"horizon_haze")
			var expected := effects._haze.a if sample.y < clock.get_day_fraction() else 0.0
			_check(is_equal_approx(haze.a, expected), "Dune rim lost the visible sky haze")
			for ridge in region._ranges:
				if ridge.visible:
					_check(ridge.stone.get_shader_parameter(&"horizon_haze") == haze,
						"Mountain and dune haze diverged")
		for ridge in region._ranges:
			var bounds := ridge.mesh.get_aabb()
			var west := ridge.position.x + bounds.position.x
			var east := ridge.position.x + bounds.end.x
			_check(ridge.in_view(west - 3550.0) and ridge.in_view(east + 3550.0),
				"Visible peaks culled before fading")
			_check(not ridge.in_view(west - 4000.0) and not ridge.in_view(east + 4000.0),
				"Kept a range past the far plane")
	board.global_position = saved_position
	effects._process(0.0)
	clock.time_normalized = saved_time
	clock._apply_time_visuals()
	dunes._sync_atmosphere()


func _check_weather(effects: Effects) -> void:
	var sample := WindStreaks.DustProfile.new()
	var shapes := {Biome.DUNES: Vector4.ONE}
	var basins: Array[Terrain.Salt] = []
	for region in ground.regions:
		var band := region.campaign_band
		wind._dust_at(-0.5 * (band.east_m + band.west_m), sample)
		var biome := band.layout.biome
		if shapes.has(biome):
			_check(shapes[biome] == sample.shape, "Wind changed on return to %s" % region.name)
		else:
			_check(not shapes.values().has(sample.shape), "Duplicate wind profile for %s" % region.name)
			shapes[biome] = sample.shape
		if region is Terrain.Salt:
			basins.append(region)
	const Profiles := preload("res://scripts/world/campaign_wind.gd").PROFILES
	for edge in ground.crossings:
		var a: Dictionary = Profiles[edge.source]
		var b: Dictionary = Profiles[edge.target]
		for t in [0.0, 0.5, 1.0]:
			wind._dust_at(edge.x + (1.0 - 2.0 * t) * Terrain.Band.Crossing.RADIUS, sample)
			_check(sample.shape.is_equal_approx(a.shape.lerp(b.shape, t))
				and sample.tint.is_equal_approx(a.tint.lerp(b.tint, t))
				and sample.density.is_equal_approx(a.density.lerp(b.density, t)),
				"Incorrect wind blend at %d m" % edge.x)
	var reduced: Variant = GameSettings.preferences.get("reduced")
	GameSettings.preferences["reduced"] = false
	# The last transition can now lead into Salt Flats. Use home for the
	# out-of-basin weather sample, then restore the actual player position.
	var saved := board.global_position
	var origin := Vector3.ZERO
	var fronts := effects._fronts
	var whirl := effects._whirl
	# Reuse the same two batches on re-entry. Move just the rider between
	# ticks to avoid a second round of level streaming.
	for i in basins.size():
		var basin := basins[i]
		var fraction := 0.26 if i == 0 else 0.64
		board.global_position.x = basin.position.x - basin.world_stretch.length_m * fraction
		effects._process(0.0)
		fronts._process(0.1)
		whirl._process(0.1)
		_check(fronts.visible and whirl.visible and fronts._drift == wind.displacement(), "Salt wind did not resume")
		var window: float = fronts._material.get_shader_parameter(&"window_x")
		_check(is_equal_approx(window, board.global_position.x - basin.position.x - fronts.Field.MIDDLE_X),
			"Salt curtains used the campaign origin")
		var local := whirl.global_position - basin.global_position
		_check(ground.region_at_x(whirl.global_position.x) == basin
			and is_equal_approx(local.y, basin.sample_height(local.x, local.z)), "Vortex missed its surface")
		GameSettings.preferences["reduced"] = true
		fronts._process(0.0)
		whirl._process(0.0)
		_check(not fronts.visible and not whirl.visible, "Reduced effects left salt weather on")
		GameSettings.preferences["reduced"] = false
		fronts._process(0.1)
		whirl._process(0.1)
		board.global_position = origin
		effects._process(0.0)
		_check(not fronts.visible and not whirl.visible and not fronts.can_process() and not whirl.can_process(),
			"Salt effects leaked outside the basin")
	board.global_position = saved
	effects._process(0.0)
	if reduced == null:
		GameSettings.preferences.erase("reduced")
	else:
		GameSettings.preferences["reduced"] = reduced
