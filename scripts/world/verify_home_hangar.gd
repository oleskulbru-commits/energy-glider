extends SceneTree

## Run with --headless --fixed-fps 60 --script res://scripts/world/verify_home_hangar.gd
const WORLD := preload("res://scenes/game_world.tscn")
const UPGRADE := preload("res://scenes/world/upgrade_tower.tscn")
const BOARD := preload("res://resources/meshes/glider_skin/gliderboard.res")
const SUIT := preload("res://resources/meshes/glider_skin/body.res")
const Density := preload("res://scripts/materials/texel_density.gd")
const INTERIOR_TEXELS_PER_METRE := Density.PROP
const AudioTeardown := preload("res://scripts/test/audio_teardown.gd")
var _failed := false


class FixedTerrain extends "res://scripts/terrain/campaign_terrain.gd":
	func _apply_session_seed() -> void:
		world_seed = 4086099912
		stream_chunks = false


func _initialize() -> void:
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failed = true


func _check_finishes(visual: Node3D) -> void:
	var board := visual.get_node("ServiceBoard") as MeshInstance3D
	# The detached drive, open hull and hatch share one mesh in hangar coordinates.
	var bounds := board.get_aabb()
	_check(board.mesh != BOARD and board.transform.is_equal_approx(Transform3D.IDENTITY)
			and bounds.position.z > 3.0 and bounds.size.y > 1.0, "Keep the split board on the lift")
	var paint := board.get_active_material(0) as StandardMaterial3D
	var original := BOARD.surface_get_material(0) as StandardMaterial3D
	_check(paint.albedo_texture == original.albedo_texture
			and paint.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS,
			"Service parts must keep the player board texture and nearest filtering")
	var kit := visual.get_node("FlightKit") as MeshInstance3D
	var fabric := kit.get_active_material(0) as StandardMaterial3D
	var suit := SUIT.surface_get_material(0) as StandardMaterial3D
	_check(fabric.albedo_texture == suit.albedo_texture
			and fabric.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS,
			"Keep the jacket on the original nearest-filtered suit material")
	for part in ["ServiceWorks", "Quarters", "ForwardImpeller", "AftImpeller"]:
		var finish := visual.get_node(part).material_override as ShaderMaterial
		_check(is_equal_approx(finish.get_shader_parameter("texels_per_metre"), INTERIOR_TEXELS_PER_METRE),
				part + " should use the interior steel density")
	var station := visual.get_node("ServiceWorks") as MeshInstance3D
	var deck := station.material_override as ShaderMaterial
	var wear := deck.get_shader_parameter("deck_wear") as Texture2D
	_check(deck.get_shader_parameter("has_deck_wear") and wear != null
			and wear.get_size() == Vector2.ONE * 20.0 * INTERIOR_TEXELS_PER_METRE,
			"Match the alloy's texel density across the 20 m deck")
	# The station combines the launch lane and outer shell in a single surface.
	var surface := station.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = surface[Mesh.ARRAY_COLOR]
	var inside := false
	var outside := false
	for i in vertices.size():
		var point := vertices[i]
		if absf(point.y) > 0.01 or absf(point.z) > 2.0:
			continue
		if absf(point.x) < 5.0:
			inside = inside or colors[i].a == 1.0
		elif point.x < -10.0:
			outside = outside or colors[i].a == 0.0
	_check(inside and outside, "Use the finer steel inside and the outdoor scale on the apron")


func _check_light_bake(visual: Node3D, clock: DayNightCycle) -> void:
	var shell := visual.get_node("ServiceWorks") as MeshInstance3D
	var quarters := visual.get_node("Quarters") as MeshInstance3D
	for mesh: MeshInstance3D in [shell, quarters]:
		_check(mesh.get_instance_shader_parameter(&"solis_bake") == true, "Enable the bake on " + mesh.name)
		var data := mesh.mesh.surface_get_arrays(0)
		var light = data[Mesh.ARRAY_CUSTOM0]
		var points: PackedVector3Array = data[Mesh.ARRAY_VERTEX]
		if not (light is PackedByteArray and light.size() == points.size() * 4):
			_check(false, "Missing packed Solis light on " + mesh.name)
			continue
		var gate := 0
		var rear := 0
		var lamps := 0
		for i in points.size():
			var point := points[i]
			lamps = maxi(lamps, light[i * 4 + 2] + light[i * 4 + 3])
			if absf(point.z) < 1.0 and absf(point.y) < 0.01:
				if point.x < -6.0 and point.x > -9.0:
					gate = maxi(gate, light[i * 4])
				if point.x > 4.0:
					rear = maxi(rear, light[i * 4])
		_check(lamps > 0, "Missing fixture bounce on " + mesh.name)
		if mesh == shell:
			_check(gate > rear * 2, "Daylight should fall off along the launch lane")
	var initial := clock.time_normalized
	var day := clock.get_day_fraction()
	var key := visual.get_node("ThresholdLight") as SpotLight3D
	var haze := visual.get_node("GateHaze") as MeshInstance3D
	var shadows := 0
	for child in visual.get_children():
		if child is Light3D:
			_check(child.distance_fade_enabled, child.name + " should fade outside the hangar")
			if child.shadow_enabled:
				shadows += 1
	_check(shadows == 1 and key.shadow_enabled, "Reserve the hangar's one shadow map for the open gate")
	_set_clock(clock, day * 0.1)
	var launch_energy := key.light_energy
	_check(key.visible and launch_energy > 0.0, "Cast a shadow through the gate at launch")
	_check(haze.visible and haze.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			and haze.get_instance_shader_parameter(&"daylight") != Vector3.ZERO, "Backlight the gate dust at launch")
	var sky: Vector3 = shell.get_instance_shader_parameter(&"gate_sky")
	var morning: Vector3 = shell.get_instance_shader_parameter(&"gate_ground")
	_check(quarters.get_instance_shader_parameter(&"gate_sky") == sky, "Match both bays to the deck")
	_check(sky.length() > 0.0 and morning.length() > 0.0, "Light the gate at launch")
	_set_clock(clock, day * 0.9)
	var evening: Vector3 = shell.get_instance_shader_parameter(&"gate_ground")
	_check(evening.x > morning.x, "The low west sun should warm the apron")
	_check(key.light_energy < launch_energy, "Reduce the gate light when the west sun reaches the deck")
	_set_clock(clock, lerpf(day, 1.0, 0.5))
	_check(not key.visible and not haze.visible and is_zero_approx(key.light_energy), "No gate spill or dust glow at night")
	for mesh: MeshInstance3D in [shell, quarters]:
		_check(mesh.get_instance_shader_parameter(&"gate_sky") == Vector3.ZERO
				and mesh.get_instance_shader_parameter(&"gate_ground") == Vector3.ZERO, "No daylight at midnight")
	_set_clock(clock, initial)


func _set_clock(clock: DayNightCycle, time: float) -> void:
	clock.time_normalized = time
	clock._apply_time_visuals()
	clock.time_changed.emit(time)


func _check_model(visual: Node3D) -> void:
	_check_finishes(visual)
	var forward := visual.get_node("ForwardImpeller") as MeshInstance3D
	var aft := visual.get_node("AftImpeller") as MeshInstance3D
	_check(forward.mesh == aft.mesh and forward.rotation.y * aft.rotation.y < 0.0,
			"Both extraction fans should be spinning in opposite directions")
	var standard := UPGRADE.instantiate()
	for part in ["Structure", "Approach", "Horizon"]:
		var home := visual.get_node(part) as MeshInstance3D
		var west := standard.get_node("OutpostVisual/" + part) as MeshInstance3D
		_check(home.visibility_range_begin == west.visibility_range_begin, part + " LOD changed")
		_check(home.mesh.surface_get_material(1) == west.mesh.surface_get_material(1), part + " alloy changed")
		if part == "Approach":
			_check(home.mesh.surface_get_arrays(2)[Mesh.ARRAY_TEX_UV] == west.mesh.surface_get_arrays(2)[Mesh.ARRAY_TEX_UV],
					"Match the solar panel grid across the two towers")
		# Only the lower core is recessed for the hangar. Keep the upper tower at full scale.
		_check(home.scale.is_equal_approx(Vector3.ONE), part + " scaled at home")
		_check(is_equal_approx(home.mesh.get_aabb().end.y, west.mesh.get_aabb().end.y),
				part + " no longer reaches the upgrade tower's antenna height")
	standard.free()
	# The decorative foundation band is solid in the source art but has no collider.
	# A physics-only launch test won't catch it cutting across the deck.
	var relay := visual.get_node("Relay") as MeshInstance3D
	for point: Vector3 in relay.mesh.get_faces():
		if point.y < 5.0 and Vector2(point.x, point.z).length_squared() < 100.0:
			_check(false, "Upgrade tower fittings inside the hangar")
			break


func _run() -> void:
	# Use the campaign's actual nodes and input. Avoid changing the user's seed
	# and starting background chunk jobs in this short-lived test.
	GameSettings.save_path = "user://verify_home_hangar.cfg"
	var world := WORLD.instantiate()
	var spawner := world.get_node("OutpostSpawner") as OutpostSpawner
	_check(spawner.home_tower_scene != null, "Load the hangar with the campaign before spawning")
	var terrain := world.get_node("TerrainManager") as TerrainManager
	var use_hangar := terrain.home_hangar
	terrain.set_script(FixedTerrain)
	terrain.home_hangar = use_hangar
	root.add_child(world)
	current_scene = world
	var rig := world.get_node("PlayerRig") as PlayerRig
	var glider := rig.get_glider()
	var camera := rig.get_follow_camera()
	var director := world.get_node("EonDirector") as EonDirector
	var picker := world.get_node("WeaponSelectMenu") as WeaponSelectMenu
	for frame in 240:
		await process_frame
		if director.startup_complete:
			break
	_check(director.startup_complete, "Campaign startup timed out")
	picker._on_weapon_pressed(&"rifle")
	picker._on_start_pressed()
	for frame in 12:
		await physics_frame
	var tower := world.get_node_or_null("OutpostSpawner/HomeTower") as UpgradeTower
	if tower == null:
		push_error("Home tower was not spawned")
		quit(1)
		return
	var home := tower.global_position
	var visual := tower.get_node("OutpostVisual")
	var ground := terrain.sample_tower_ground(home)
	for path in [^"Structure", ^"Approach", ^"Horizon", ^"Relay", ^"ServiceWorks"]:
		_check(visual.get_node(path).get_instance_shader_parameter(&"tower_ground") == ground,
				"Missing local ground colour on " + str(path))
	var contact := visual.get_node("GroundContact") as Decal
	_check(contact.cull_mask == TerrainManager.GROUND_LIGHT_MASK and contact.distance_fade_enabled,
			"Project Solis contact only onto nearby terrain")
	_check(contact.texture_albedo.get_size().is_equal_approx(Vector2(contact.size.x, contact.size.z) * Density.WORLD),
			"Match the Solis footprint to the sand texel grid")
	_check_model(visual)
	_check_light_bake(visual, world.get_node("DayNightCycle"))
	var spawn := rig.get_spawn_position()
	_check(tower.is_home and not tower.is_upgrade_stop(), "Home must remain a non-shop hub")
	_check(terrain.inside_home_hangar(spawn) and spawn.distance_to(home) < 4.0, "Start inside the bay")
	_check(camera.global_position.x > spawn.x and camera.get_forward_flat().x < -0.99, "Face west")
	_check(terrain.inside_home_hangar(camera.global_position), "Camera should start inside")
	var floor_y := terrain.sample_height(home.x, home.z)
	for offset in [-15, -10, -5, 0, 5]:
		_check(is_equal_approx(floor_y, terrain.sample_height(home.x + offset, home.z)), "Uneven deck")
	var pickup := director.get_eon_position() - spawn
	_check(pickup.x < -70.0 and absf(pickup.z) < -0.2 * pickup.x, "First E.O.N is outside the door view")

	# A player turning the far camera to either side must see the room, not the back of its walls.
	var space := glider.get_world_3d().direct_space_state
	camera.cycle_distance_preset()
	for side in [-1.0, 1.0]:
		camera.snap_follow_yaw(PlayerRig.SPAWN_YAW_WEST + side * PI / 2.0)
		camera.set_orbit_hold(true)
		camera.follow(glider, glider.get_yaw(), Vector3.ZERO, 0.016, true, terrain)
		var eye := camera.global_position
		var focus := glider.global_position + Vector3.UP * (camera.pivot_height + camera.look_height)
		var sight := PhysicsRayQueryParameters3D.create(focus, eye, 16)
		_check(space.intersect_ray(sight).is_empty() and absf(eye.z - home.z) < 7.0, "Camera crossed a bay")
	camera.cycle_distance_preset()
	camera.cycle_distance_preset()
	rig.snap_camera_now()

	var indoor := false
	var outside := false
	var wake := glider.get_node("HoverDust/Wake") as GPUParticles3D
	Input.action_press("move_forward")
	for frame in 200:
		await physics_frame
		var x := glider.global_position.x - home.x
		if x < -4.0 and x > -9.5:
			indoor = true
			_check(not glider.is_sail_deployed() and not wake.emitting, "Mast or sand inside the bay")
		if x < -12.0 and x > -14.5:
			outside = true
			_check(glider.is_sail_deployed() and not wake.emitting, "Sail or wake timing on the apron")
		if x < -24.0:
			break
	Input.action_release("move_forward")
	_check(indoor and outside and glider.global_position.x < home.x - 24.0, "Launch path obstructed")
	_check(wake.emitting and glider.velocity.x < -8.0, "Glide freely on the sand")
	director.awaiting_death_choice = true
	director.request_try_again()
	_check(glider.global_position.distance_to(spawn) < 0.15, "Retry should return to the bunk and bench")
	_check(terrain.inside_home_hangar(camera.global_position), "Reset the camera on retry")
	paused = false
	await AudioTeardown.new().unload_scene(self)
	if not _failed:
		print("Home hangar verification passed.")
	quit(1 if _failed else 0)
