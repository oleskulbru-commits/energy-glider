extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_canyons.gd
const Fixture := preload("res://scripts/test/terrain_fixture.gd")
const Sandbox := preload("res://scripts/test/canyons_test.gd")
const Plan := Sandbox.Plan
const Detail := Sandbox.CanyonTerrain.CliffRocks
var course: Sandbox
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _press(key: Key) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = key
	root.push_input(event)


func _wait_for_load() -> void:
	for frame in 2400:
		await process_frame
		if not course.loading.visible and course.terrain.course_ready():
			await physics_frame
			return
	_check(false, "Loading timed out")


func _run() -> void:
	await _verify_course()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Canyons audio survived teardown")
	if not failed:
		print("Canyons verification passed.")
	quit(1 if failed else 0)


func _verify_course() -> void:
	var scene := Fixture.canyons()
	root.add_child(scene)
	current_scene = scene
	var layouts := {}
	for s in Plan.TEST_SEEDS:
		course = current_scene.get_node("SubViewport/Course")
		await _wait_for_load()
		_check(course.terrain.world_seed == s, "Seed switch failed")
		var plan := course._manager.plan
		layouts[Vector2i(plan.route_z(590), plan.route_z(1590))] = true
		_check_course(plan)
		if s == Plan.TEST_SEEDS.front():
			_check_bank_lighting()
			await _check_controls()
			await _check_streaming()
		# Preserve the terrain-only crossing test, including its strict
		# clearance and steering checks, independent of combat knockback.
		_check(not course.enemies_enabled, "Seed change re-enabled combat")
		await _cross(false)
		await _cross(true)
		for reach in plan.reaches:
			await _boost_bank(reach)
		if s != Plan.TEST_SEEDS.back():
			_press(KEY_N)
			for frame in 2400:
				await process_frame
				if current_scene != null and not is_instance_valid(course):
					break
			if current_scene == null or is_instance_valid(course):
				_check(false, "Next seed failed to load")
				return
	_check(layouts.size() == Plan.TEST_SEEDS.size(), "Repeated canyon layout")
	await _wait_for_load()


func _check_course(plan: Plan) -> void:
	var terrain := course.terrain
	_check_materials()
	_check_gravel(plan)
	_check_cliff_detail()
	_check_upper_walls(plan)
	for tower in course.towers:
		var p := tower.global_position
		var target := 1.0 if tower.tower_index == 2 else 0.0
		_check(terrain.region_at(p) == target, "Incorrect tower blend")
		_check(absf(p.y - terrain.sample_height(p.x, p.z) - UpgradeTower.GROUND_OFFSET) < 0.01,
				"Floating tower")
	for i in 12:
		var pad := Plan.TOWER + Vector2.from_angle(i * TAU / 12.0) * 30.0
		_check(absf(terrain.sample_height(pad.x, pad.y) - 8.0) < 0.01, "Uneven tower pad")
		_check(not plan.clear_for_rock(pad, 2.0), "Rock allowed on pad")

	var replay := Plan.new(terrain.world_seed, terrain.width_scale)
	var first := plan.reaches[0]
	var second := plan.reaches[1]
	_check(plan.route_z(first.fork) * plan.route_z(second.fork) < 0.0, "Repeated fork direction")
	_check(first.cut_half_width(first.slot) > second.cut_half_width(second.slot), "Missing harder second cut")
	for reach in plan.reaches:
		var pair := reach.lines(reach.fork)
		var mid := (pair.x + pair.y) * 0.5
		_check(absf(pair.x - pair.y) > 110.0, "Fork too narrow")
		_check(terrain.sample_height(-reach.fork, mid) > 25.0, "Missing divider")
		_check(terrain.sample_height(-reach.sweep, 0.0) > 30.0, "Straight shortcut through bend")
		var wide := 0.0
		var tight := 0.0
		var previous := Vector2.ZERO
		var turning := Vector2.ZERO
		for west in range(roundi(reach.start), roundi(reach.finish), 4):
			var lines := reach.lines(west)
			_check(lines.x == replay.route_z(west) and lines.y == replay.route_z(west, true),
					"Layout changed on replay")
			var dz := reach.lines(west + 4) - lines
			wide += Vector2(4.0, dz.x).length()
			tight += Vector2(4.0, dz.y).length()
			var heading := Vector2(atan2(dz.x, 4.0), atan2(dz.y, 4.0))
			turning += (heading - previous).abs()
			previous = heading
		_check(wide - tight > 30.0 and wide - tight < 75.0, "Inside distance advantage out of range")
		_check(turning.y > turning.x + deg_to_rad(10.0), "Inside cut should require more steering")
		_check_approach(reach)
		_check_banking(reach.fork)
		_check_banking(reach.sweep)
		for side: float in [-1.0, 1.0]:
			_check_wall(reach.sweep, side)


func _check_materials() -> void:
	var terrain := course._manager
	var sand := terrain.sand_material as StandardMaterial3D
	var density := sand.albedo_texture.get_width() * sand.uv1_scale.x
	var scans := {
		"crust": "canyon_sandstone_rock_vimldgeg",
		"bedding": "layered_rock_cliff_ulliefuew",
		"eroded_surface": "eroded_sandstone_cliff_veikdej",
		"scree_surface": "rocky_sand_vdzffgs",
	}
	var ground := terrain._surface
	var cliffs := terrain._cliff_surface
	var loose := terrain._rock_material
	_check(cliffs.get_shader_parameter("cliff_overlay") and loose.get_shader_parameter("loose_rock"),
			"Cliffs and fallen rocks lost their mesh shading")
	_check(terrain._stone.surface_get_material(0) == loose, "Loose stones lost their canyon material")
	for material: ShaderMaterial in [ground, cliffs, loose]:
		_check(material.get_shader_parameter("sediment_mask") == terrain.weathering_mask
				and material.get_shader_parameter("weathering") == terrain.weathering_mask,
				"Sediment blending must reuse the same weathering map on all surfaces")
		_check(material.shader == ground.shader and material.get_shader_parameter("sand") == sand.albedo_texture
				and material.get_shader_parameter("ripples") == sand.normal_texture
				and is_equal_approx(material.get_shader_parameter("texels_per_metre"), density),
				"Canyon sand or rock scale changed across meshes")
	for channel: String in scans:
		var size := Vector2i(256, 128 if channel == "eroded_surface" else 256)
		for suffix: String in ["_color", "_surface"]:
			var key := channel if suffix == "_surface" else channel.trim_suffix("_surface") + "_color"
			var tile := ground.get_shader_parameter(key) as Texture2D
			_check(tile != null and tile.resource_name == scans[channel] + suffix
					and cliffs.get_shader_parameter(key) == tile and loose.get_shader_parameter(key) == tile,
					"Missing or unshared canyon scan " + key)
			var image := tile.get_image() if tile else null
			_check(image != null and image.get_size() == size and image.get_format() == Image.FORMAT_RGBA8
					and image.get_mipmap_count() == 8, "Incorrect scan dimensions, packing or mipmaps for " + key)


func _check_bank_lighting() -> void:
	var bake := Sandbox.CanyonTerrain.BANKS
	var terrain := course._manager
	var source := Detail.new()
	_check(terrain._stone.surface_get_arrays(0)[Mesh.ARRAY_CUSTOM0] == bake.talus,
			"Loose stones lost their lighting")
	_check(bake.transfer.size() == Detail.ROOF and bake.coverage.size() == Detail.ROOF
			and bake.bounds.size() == Detail.ROOF, "Incomplete bank bake")
	for id in Detail.ROOF:
		var material := terrain._cliff_surface if id >= Detail.FIRST else terrain._rock_material
		var mesh := terrain._rocks.mesh_for(id, material)
		var lit := mesh.surface_get_arrays(0)
		var raw := source.mesh_for(id, null).surface_get_arrays(0)
		for channel in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_INDEX, Mesh.ARRAY_TEX_UV]:
			_check(lit[channel] == raw[channel], "Lighting changed rock %d geometry or UVs" % id)
		_check(lit[Mesh.ARRAY_CUSTOM0] == bake.transfer[id] and bake.transfer[id].size() == 4 * mesh.surface_get_array_len(0),
				"Stale bank transfer for rock %d" % id)
		_check(bake.coverage[id].size() == bake.SIDE * bake.SIDE, "Missing contact grid for rock %d" % id)

	# Check the direction of the traced transfer, not just its byte count.
	var ledge := source.mesh_for(Detail.OVERHANG, null).surface_get_arrays(0)
	var light: PackedByteArray = bake.transfer[Detail.OVERHANG]
	var return_light := 0
	var sky_light := 0
	for i in ledge[Mesh.ARRAY_VERTEX].size():
		if ledge[Mesh.ARRAY_VERTEX][i].y < 20.0:
			continue
		var up: float = ledge[Mesh.ARRAY_NORMAL][i].y
		var sky_minus_sand := light[4 * i] - light[4 * i + 1]
		if up < -0.5:
			return_light -= sky_minus_sand
		elif up > 0.5:
			sky_light += sky_minus_sand
	_check(return_light > 0 and sky_light > 0, "Expected sky on top and sand bounce under the ledge")

	# Put a rotated ledge and a suspended copy on the same 4 m grid.
	var grid := PackedVector3Array()
	for row in 65:
		for col in 65:
			grid.append(Vector3(4 * col - 128, 0, 4 * row - 128))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = grid
	var pose := Transform3D(Basis(Vector3.UP, 0.72), Vector3(-48, 0, 0))
	bake.stamp(arrays, {Detail.OVERHANG: [pose, pose.translated(Vector3(96, 45, 0))]})
	var shade: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
	_check(shade[(32 * 65 + 20) * 4 + 1] > 128, "No contact shade beneath the ledge")
	_check(shade[(32 * 65 + 32) * 4 + 1] == 0 and shade[(32 * 65 + 44) * 4 + 1] == 0,
			"Bank shade leaked onto the route or below a floating shelf")
	var lanes := PackedVector2Array()
	lanes.resize(grid.size())
	# Translating the whole wash up a climb must preserve the contact patch.
	var raised := arrays.duplicate()
	var shift := Vector3.UP * 68.0
	raised[Mesh.ARRAY_VERTEX] = Transform3D(Basis.IDENTITY, shift) * grid
	var grade := PackedVector2Array()
	grade.resize(grid.size())
	grade.fill(Vector2(shift.y, 0))
	raised[Mesh.ARRAY_TEX_UV] = grade
	lanes.fill(Vector2(-200, 200))
	raised[Mesh.ARRAY_TEX_UV2] = lanes
	bake.stamp(raised, {Detail.OVERHANG: [pose.translated(shift)]})
	_check(raised[Mesh.ARRAY_CUSTOM0] == shade, "Bank contact changed on the high approach")
	lanes.fill(Vector2(-8, 8))
	arrays[Mesh.ARRAY_TEX_UV2] = lanes
	bake.stamp(arrays, {Detail.OVERHANG: [pose]})
	shade = arrays[Mesh.ARRAY_CUSTOM0]
	for row in [30, 34]:
		_check(shade[(row * 65 + 20) * 4 + 1] == 0, "Contact shade obscured a riding line")


func _check_gravel(plan: Plan) -> void:
	var terrain := course._manager
	var field := terrain._height_sampler as Sandbox.CanyonTerrain.Field
	for reach in plan.reaches:
		for inside in [false, true]:
			var west := reach.slot if inside else reach.fork
			var z := plan.route_z(west, inside)
			var width := reach.cut_half_width(west) if inside else reach.half_width(west)
			for side in [-1.0, 0.0, 1.0]:
				var point := Vector3(-west, 0.0, z + side * width)
				point.y = terrain.sample_height(point.x, point.z)
				var gravel := terrain._ground_color(field, point).b
				_check(gravel < 0.001 if side == 0.0 else gravel > 0.95,
						"Gravel should follow the banks and leave the route clear at %s" % point)


func _check_cliff_detail() -> void:
	var terrain := course._manager
	var grids := (terrain._height_sampler as Sandbox.CanyonTerrain.Field).cliff_grids
	var counts: Dictionary[int, int] = {}
	var lower_walls := [false, false]
	var upper_walls := [false, false]
	var gates := []
	_check(terrain._surface.get_shader_parameter("weathered"), "Missing rock weathering")
	for key: Vector2i in terrain._active_chunks:
		var walls := terrain._active_chunks[key].get_node_or_null("CliffDetail") as Node3D
		if not walls:
			continue
		_check(walls.visible, "Cliff detail hidden at startup")
		# Headless MultiMesh reads return identity. Replay the worker on the
		# same grid to check the rotated footprints of the rendered batches.
		var field := terrain._new_field()
		field.cliff_grids[key] = grids[key]
		var batches := terrain._new_scatter().scatter(field, key, terrain.world_seed)
		for wall: MultiMeshInstance3D in walls.get_children():
			var id := int(wall.name.get_slice("_", 1))
			var mesh := wall.multimesh.mesh
			_check(mesh.surface_get_material(0) == terrain._cliff_surface, "Cliff lost canyon bedding")
			_check(wall.multimesh.instance_count == batches[id].size(), "Cliff placement changed on replay")
			counts[id] = counts.get(id, 0) + wall.multimesh.instance_count
			var box := mesh.get_aabb()
			for placement: Transform3D in batches[id]:
				var p := placement.origin
				var plan := terrain.plan_at(p.z)
				if id < Detail.SPLIT:
					var crest := p.y + box.end.y * placement.basis.y.y
					if crest < 39.0 and plan.bank_distance(-p.x, p.z) < 46.0:
						lower_walls[int(-p.x >= Plan.CENTER)] = true
					if crest > 200.0:
						upper_walls[int(-p.x >= Plan.CENTER)] = true
				elif id == Detail.GATE:
					gates.append(signf(p.z - plan.route_z(-p.x)))
				elif id == Detail.SPLIT:
					var pair := plan.reaches[0].lines(-p.x)
					_check((p.z - pair.x) * (p.z - pair.y) < 0.0, "Crown missed the divider")
				elif id == Detail.OVERHANG:
					_check(is_equal_approx(-p.x, plan.reaches[1].slot), "Overhang missed the second slot")
				# A long shelf can cut through an apex with all four corners clear.
				for x in 9:
					for z in [box.position.z, box.end.z]:
						var at := placement * Vector3(box.position.x + box.size.x * x / 8.0, 0, z)
						_check(plan.bank_distance(-at.x, at.z) > 0.0,
								"Cliff detail reached the riding line at %s" % at)
	for id in range(Detail.FIRST, Detail.SPLIT):
		_check(counts.has(id), "Missing cliff variant %d" % id)
	_check(not lower_walls.has(false),
			"Both canyon reaches need exposed ledges near rider height")
	_check(not upper_walls.has(false), "Both canyon reaches need upper cliff detail")
	for id in [Detail.SPLIT, Detail.OVERHANG, Detail.COLLAPSE]:
		_check(counts.get(id, 0) == 1, "Missing or duplicate landmark %d" % id)
	_check(gates.size() == 2 and gates.has(1.0) and gates.has(-1.0), "Tower approach lost its framing")
	_check(counts.has(Detail.SLIDE) and counts.has(Detail.SHINGLE), "Missing cliff-foot debris")


func _check_approach(reach: Plan.Reach) -> void:
	var wide := reach.half_width(reach.fork)
	var slot := reach.cut_half_width(reach.slot)
	_check(wide >= 30.0 and wide <= 40.0 and slot >= 10.0 and slot <= 12.0, "Channel widths out of range")
	_check(reach.cut_half_width(reach.slot - 55.0) >= 15.0 and reach.cut_half_width(reach.slot + 55.0) >= 15.0,
			"Slot should only narrow briefly")
	for side: float in [-1.0, 1.0]:
		_check(reach.half_width(reach.fork + side * 218.0) > wide + 15.0, "Missing approach or exit space")

	# Check real terrain and scattered collision shapes from chase height.
	# Look beyond the nose so an unobstructed view of the tip alone can't pass.
	var space := course.glider.get_world_3d().direct_space_state
	var approach := reach.lines(reach.preview)
	var eye := Vector3(-reach.preview, 0, (approach.x + approach.y) * 0.5)
	eye.y = course.terrain.sample_height(eye.x, eye.z) + 3.0
	_check(reach.nose - reach.preview >= 80.0, "Too little time to choose a line")
	var west := reach.nose + 25.0
	for inside in [false, true]:
		var z := course._manager.plan.route_z(west, inside)
		var target := Vector3(-west, course.terrain.sample_height(-west, z) + 0.5, z)
		var ray := PhysicsRayQueryParameters3D.create(eye, target, 1)
		_check(space.intersect_ray(ray).is_empty(), "Fork entrance hidden from %s to %s" % [eye, target])


func _check_banking(west: float) -> void:
	var z := course._manager.plan.route_z(west)
	var y := course.terrain.sample_height(-west, z)
	var outer := course.terrain.sample_height(-west, z + signf(z) * 24.0)
	var inner := course.terrain.sample_height(-west, z - signf(z) * 24.0)
	_check(outer > y + 2.5 and outer < y + 7.0 and outer > inner + 2.0,
			"Missing or reversed sand bank at %s" % west)


func _check_upper_walls(plan: Plan) -> void:
	# Check both walls from the riding surface, including the wider tower
	# basin. A distant high plateau alone should not satisfy the test.
	var space := course.glider.get_world_3d().direct_space_state
	for west: float in [800.0, Plan.CENTER, 1700.0]:
		var reach := plan.reaches[int(west >= Plan.CENTER)]
		var pair := reach.lines(west)
		var floor_y := course.terrain.sample_height(-west, pair.x)
		for side: float in [-1.0, 1.0]:
			var edge := maxf(side * pair.x + reach.half_width(west), side * pair.y + reach.cut_half_width(west))
			var bluff := course.terrain.sample_height(-west, side * (edge + 80.0))
			var z := side * (edge + 170.0)
			var rim := Vector3(-west, course.terrain.sample_height(-west, z), z)
			_check(bluff - floor_y > 150.0 and rim.y - floor_y > 380.0 and rim.y - bluff > 90.0,
					"Missing upper cliff tiers at %s" % rim)
			var ray := PhysicsRayQueryParameters3D.create(rim + Vector3.UP, rim + Vector3.DOWN, 1)
			var hit := space.intersect_ray(ray)
			_check(not hit.is_empty() and hit.position.distance_to(rim) < 0.02,
					"Missing upper cliff collision at %s" % rim)


func _check_wall(west: float, side: float) -> void:
	# Verify the steepest part of each wall against its actual physics mesh.
	var space := course.glider.get_world_3d().direct_space_state
	var z := course._manager.plan.route_z(west)
	var steepest := 0.0
	var point := Vector3.ZERO
	for step in range(12, 90):
		var at := z + step * side
		var y := course.terrain.sample_height(-west, at)
		var slope := absf(y - course.terrain.sample_height(-west, at - side))
		if slope > steepest:
			point = Vector3(-west, y, at)
			steepest = slope
	var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP, point + Vector3.DOWN, 1)
	var hit := space.intersect_ray(ray)
	# A projecting rock can be in front of this exact grid triangle (8632).
	# Verify its ownership and still check the original surface underneath.
	if not hit.is_empty() and hit.collider.name == &"BankCollision":
		_check(hit.collider.is_in_group(&"canyon_solid") and hit.position.y >= point.y,
				"Invalid bank in front of the cliff at %s" % point)
		ray.exclude = [hit.rid]
		hit = space.intersect_ray(ray)
	_check(steepest > 1.0 and not hit.is_empty() and hit.position.distance_to(point) < 0.02,
			"Cliff collision disagrees with board probe at %s" % point)


func _check_controls() -> void:
	var combat := course.combat
	_check(course.enemies_enabled and combat.rifle.get_projectile_count() == 2, "Missing starting loadout")
	var shot: RifleBullet
	for tick in 300:
		await physics_frame
		shot = get_first_node_in_group(WeaponTargeting.RETICLE_SOURCES) as RifleBullet
		if shot != null:
			break
	_check(shot != null, "Rifle never engaged the opening pack")
	var shot_pos := shot.global_position if shot != null else Vector3.ZERO
	var p := course.glider.global_position
	_press(KEY_M)
	await _wait_for_load()
	_check(course._manager.surveying and course.glider.freeze and course._overview.current, "Map did not pause flight")
	for tick in 75:
		await physics_frame
	_check(not course.environment.volumetric_fog_enabled, "Sun shafts obscured the overhead map")
	_check(not combat.can_process() and not combat.rifle.can_process() and is_instance_valid(shot)
			and shot.global_position.is_equal_approx(shot_pos), "Combat advanced on the map")
	_press(KEY_M)
	await _wait_for_load()
	_check(course.rig.get_follow_camera().current and not course.glider.freeze and
			p.distance_to(course.glider.global_position) < 0.5, "Map moved the board or lost camera")
	for tick in 240:
		await physics_frame
		if combat.get_child_count() < 3:
			break
	_check(combat.get_child_count() < 3, "Rifle did not kill a crawler after closing the map")
	for key in [KEY_4, KEY_5, KEY_6, KEY_7]:
		_press(key)
		await _wait_for_load()
		await physics_frame
		var reach := course._manager.plan.reaches[int(key >= KEY_6)]
		var west := reach.fork - 115.0
		var z := course._manager.plan.route_z(west, key == KEY_5 or key == KEY_7)
		var pos := course.glider.global_position
		_check(Vector2(pos.x + west, pos.z - z).length() < 0.5, "Wrong fork checkpoint")
		_check(combat.get_child_count() == 3 and get_node_count_in_group("charger_pill") == 1,
				"Wrong pack after changing checkpoint")
		for bug: SwarmPill in combat.get_children():
			var at := bug.global_position
			var route := course._manager.plan.route_z(-at.x, key == KEY_5 or key == KEY_7)
			_check(absf(at.z - route) <= 6.0 and absf(at.y - course.terrain.sample_height(at.x, at.z)) < 1.0,
					"Enemy spawned off the selected channel")

	var start := course.glider.global_position
	combat.health.take_damage(combat.health.get_max())
	await physics_frame
	_check(course.glider.is_run_ended() and combat.get_child_count() == 0, "Death left active enemies")
	_press(KEY_T)
	await _wait_for_load()
	await physics_frame
	_check(not course.glider.is_run_ended() and combat.health.get_ratio() == 1.0
			and start.distance_to(course.glider.global_position) < 0.5 and combat.get_child_count() == 3,
			"Retry did not restore the encounter and health")
	_press(KEY_F)
	await physics_frame
	_check(not course.enemies_enabled and combat.get_child_count() == 0
			and get_node_count_in_group(WeaponTargeting.RETICLE_SOURCES) == 0, "Combat toggle left enemies or shots")


func _check_streaming() -> void:
	var terrain := course._manager
	var field := terrain._height_sampler as Sandbox.CanyonTerrain.Field
	var original := terrain.sample_height(-1250.0, 256.0)
	_press(KEY_V)
	_check(not terrain.cliff_detail, "Cliff comparison did not switch off")
	for material: ShaderMaterial in [terrain._surface, terrain._cliff_surface, terrain._rock_material]:
		_check(not material.get_shader_parameter("weathered"), "Cliff comparison left weathering on")
	for z in [Plan.SPAN, -Plan.SPAN, 0.0]:
		var p := Vector3(-1250.0, 0.0, z)
		course._jump_to(p)
		await _wait_for_load()
		var dust: Color = course.sky.get_shader_parameter("horizon_haze")
		_check(dust.a > 0.0 and Color(dust, 1.0).is_equal_approx(course.environment.fog_light_color),
				"Canyon sky and ground haze diverged")
		_check(field.cliff_grids.has(terrain._world_to_chunk(p)), "No grid after streaming")
		var horizon := terrain._distant_dunes.material_override as ShaderMaterial
		var basin: Vector4 = horizon.get_shader_parameter("resident_basin")
		_check(is_equal_approx(basin.y, p.z) and basin.z > 800.0 and basin.w > 400.0,
				"Distant dunes can cover the loaded canyon floor")
		_check_gravel(field.plan_at(z))
		for key in field.cliff_grids:
			_check(terrain._active_chunks.has(key), "Unloaded cliff grid retained")
			var walls := terrain._active_chunks[key].get_node_or_null("CliffDetail") as Node3D
			_check(not walls or not walls.visible, "Cliff detail reappeared after streaming")
	_press(KEY_V)
	_check(terrain.cliff_detail, "Cliff comparison did not switch on")
	for material: ShaderMaterial in [terrain._surface, terrain._cliff_surface, terrain._rock_material]:
		_check(material.get_shader_parameter("weathered"), "Cliff comparison lost weathering")
	_check(is_equal_approx(original, terrain.sample_height(-1250.0, 256.0)), "Cliff changed after reload")


func _steer(look_ahead: float, dz: float) -> void:
	var board := course.glider
	var aim := atan2(-look_ahead, dz)
	var turn := angle_difference(aim, board.get_yaw()) * 2.65 + board.get_yaw_velocity() * 0.18
	Input.action_press("steer_right", clampf(turn, 0.0, 1.0))
	Input.action_press("steer_left", clampf(-turn, 0.0, 1.0))


func _boost_bank(reach: Plan.Reach) -> void:
	# Drive up the outside shoulder, hold boost through the apex and
	# steer back to the centre on exit. Use the glider's normal charge.
	course._approach(reach.fork - 154.0)
	await _wait_for_load()
	var board := course.glider
	var plan := course._manager.plan
	var side := signf(plan.route_z(reach.fork))
	var high := 0.0
	var speed := INF
	var clear := true
	Input.action_press("move_forward")
	for tick in 1200:
		await physics_frame
		var p := board.global_position
		var dx := -p.x - reach.fork
		if plan.bank_distance(-p.x, p.z) >= 0.0 or p.y <= course.terrain.sample_height(p.x, p.z):
			clear = false
			break
		if dx >= 144.0:
			break
		if dx > -80.0 and dx < 66.0:
			Input.action_press("boost")
		else:
			Input.action_release("boost")
		if absf(dx) < 25.0:
			speed = minf(speed, board.get_horizontal_speed())
			high = maxf(high, (p.z - plan.route_z(-p.x)) * side)
		var offset := 17.0 * side * (1.0 - smoothstep(0.0, 124.0, absf(dx + 38.0)))
		_steer(38.0, plan.route_z(-p.x + 38.0) + offset - p.z)
	for action in ["move_forward", "boost", "steer_left", "steer_right"]:
		Input.action_release(action)
	_check(clear and -board.global_position.x >= reach.fork + 144.0 and high > 12.0
			and speed >= 0.95 * GliderPhysics.flat_max_speed(true), "Boosted bank failed at %s" % reach.fork)


func _cross(inside: bool) -> void:
	_press(KEY_R)
	await _wait_for_load()
	var dust: Color = course.sky.get_shader_parameter("horizon_haze")
	_check(is_zero_approx(dust.a), "Canyon haze carried into the open dunes")
	var board := course.glider
	var plan := course._manager.plan
	var min_clearance := INF
	var deviation := 0.0
	var finish: float = course.towers.back().position.x
	Input.action_press("move_forward")
	for tick in 9000:
		await physics_frame
		var p := board.global_position
		min_clearance = minf(min_clearance, p.y - course.terrain.sample_height(p.x, p.z))
		deviation = maxf(deviation, absf(plan.route_z(-p.x, inside) - p.z))
		if p.x < finish or deviation > 45.0:
			break
		# Follow the bend with the ordinary player controls, without jumping or boosting.
		_steer(32.0, plan.route_z(-p.x + 32.0, inside) - p.z)
	Input.action_release("move_forward")
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	print("Seed ", course.terrain.world_seed, "  ", "inside" if inside else "outside",
		"  finish ", board.global_position.round(), "  deviation ", snappedf(deviation, 0.1),
		"  clearance ", snappedf(min_clearance, 0.01))
	_check(board.global_position.x < finish and min_clearance > 0.0 and deviation < 16.0, "Crossing failed")
