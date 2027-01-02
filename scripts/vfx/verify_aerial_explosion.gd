extends SceneTree

const VfxFlipbookScript = preload("res://scripts/vfx/vfx_flipbook.gd")
const AerialExplosionVfxScript = preload("res://scripts/vfx/aerial_explosion_vfx.gd")
const ExplosionSparkVfxScript = preload("res://scripts/vfx/explosion_spark_vfx.gd")
const SandParticleVfxScript = preload("res://scripts/vfx/sand_particle_vfx.gd")
const DefaultPreset = preload("res://assets/vfx/explosions/presets/aerial_explode_1.tres")
const DroneExplosionPreset = preload("res://assets/vfx/explosions/presets/aerial_explode_drone.tres")
const ExplosionShaderPath := "res://assets/vfx/shaders/aerial_explosion.gdshader"
const GroundBurnDecalVfxScript = preload("res://scripts/vfx/ground_burn_decal_vfx.gd")
var _failed := false


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_verify_preset()
	_verify_shader()
	_verify_drone_kills()
	_verify_explosion_shake()
	await _verify_fire_exposure()
	await _verify_impact_lighting()
	await _verify_spawn()
	if not _failed:
		print("Aerial explosion verification passed.")
	quit(int(_failed))


func _verify_fire_exposure() -> void:
	var presets: Array[AerialExplosionPreset] = [
		DefaultPreset, RocketBlast.explosion_preset(), RocketBlast.explosion_preset(DroneExplosionPreset),
		preload("res://assets/vfx/explosions/presets/drone_destruction.tres"),
		AerialExplosionVfx.LaserStrikePreset,
	]
	for preset in presets:
		_fail_unless(is_equal_approx(preset.emission_strength, 1.0)
			and is_equal_approx(preset.alpha_scale, DefaultPreset.alpha_scale),
			"Fire exposure should be shared across explosion presets")
	if DisplayServer.get_name() == "headless":
		return

	# Render a known hot texel through each real material. Changing a uniform
	# alone won't catch an unshaded shader that ignores its brightness control.
	var viewport := SubViewport.new()
	viewport.size = Vector2i(64 * (presets.size() + 1), 64)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1.0
	camera.position.z = 30.0
	camera.environment = preload("res://assets/environment/game_world_env.tres").duplicate()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color.BLACK
	camera.environment.glow_enabled = false
	camera.environment.fog_enabled = false
	viewport.add_child(camera)
	var image := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	image.fill(Color.WHITE)
	var hot := ImageTexture.create_from_image(image)
	for i in presets.size() + 1:
		var mat := AerialExplosionVfx.duplicate_material(presets[i % presets.size()])
		AerialExplosionVfx.set_frame_texture(mat, hot)
		if i == presets.size():
			mat.set_shader_parameter(&"emission_strength", 0.5)
		var plane := MeshInstance3D.new()
		plane.mesh = QuadMesh.new()
		plane.material_override = mat
		plane.position.x = i - 0.5 * presets.size()
		viewport.add_child(plane)
	await RenderingServer.frame_post_draw
	var result := viewport.get_texture().get_image()
	var reference := result.get_pixel(32, 32)
	# Hot gold reaches the shoulder of the game's tone map. The blue
	# channel still distinguishes the brighter core from a clipped white disc.
	_fail_unless(reference.r > 0.95 and reference.g > 0.93
		and reference.b > 0.66 and reference.b < 0.8,
		"Fire core should be hot gold with room for a brighter ignition")
	for i in range(1, presets.size()):
		var pixel := result.get_pixel(32 + i * 64, 32)
		_fail_unless(absf(pixel.get_luminance() - reference.get_luminance()) < 0.025,
			"Identical fire cores differ in brightness")
	var dimmed := result.get_pixel(32 + presets.size() * 64, 32)
	_fail_unless(dimmed.g < reference.g - 0.1, "Reducing fire exposure had no visible effect")
	viewport.queue_free()


func _verify_impact_lighting() -> void:
	var view := SubViewport.new()
	view.size = Vector2i(64, 64)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var budget := DebrisBudget.new()
	view.add_child(budget)
	var camera := Camera3D.new()
	camera.position = Vector3(0.0, 10.0, 0.5)
	camera.rotation.x = -PI * 0.5
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color.BLACK
	view.add_child(camera)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	floor_mesh.scale = Vector3.ONE * 10.0
	view.add_child(floor_mesh)

	var preset := RocketBlast.explosion_preset()
	var hit := AerialExplosionVfx.new()
	view.add_child(hit)
	hit.configure(preset, 1.0, 0.0, true, 0.0)
	hit._mesh.hide() # Measure only the light reflected by the ground.
	var light := hit._flash_light
	_fail_unless(light != null and not light.shadow_enabled and light.global_position.y > 0.0,
		"A ground impact needs a raised, shadowless light")
	if light == null:
		view.free()
		return
	var pool := budget.explosion_lights
	var shared := pool.flash(budget, light.global_position + Vector3.RIGHT, preset, 1.0, false)
	_fail_unless(shared == light, "Adjacent impacts should share the same flash")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var pixel := view.get_texture().get_image().get_pixel(43, 32)
		_fail_unless(pixel.r > 0.25 and pixel.r > pixel.b, "No warm spill on the ground")
	await create_timer(0.55).timeout
	_fail_unless(not light.visible and not light.is_processing() and is_zero_approx(light.light_energy),
		"The light should stop before the billboard retires")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var unlit := view.get_texture().get_image().get_pixel(43, 32)
		_fail_unless(unlit.r < 0.05, "Ground still lit after the flash")

	var air := Vector3(0, 7, -2)
	var airborne := AerialExplosionVfx.new()
	view.add_child(airborne)
	airborne.position = air
	airborne.configure(preset, 1.0, 0.0, true, air.y)
	_fail_unless(airborne._flash_light == light and light.global_position == air and light.visible
		and is_equal_approx(light.light_energy, preset.light_energy), "Flash failed to restart in midair")
	_fail_unless(pool.flash(budget, Vector3.FORWARD * 160.0, preset, 1.0, false) == null,
		"A distant fireball should not consume a light")
	budget.reset()
	var drone := RocketBlast.explosion_preset(DroneExplosionPreset)
	var first := pool.flash(budget, air, drone, 1.0, false)
	var overlap := pool.flash(budget, air + Vector3.RIGHT * 11.0, drone, 1.0, false)
	var separate := pool.flash(budget, air + Vector3.LEFT * 20.0, drone, 1.0, false)
	_fail_unless(first != null and overlap == first and separate != null and separate != first,
		"Only overlapping rocket impacts should share the same light")
	budget.reset()
	for i in 40:
		var point := Vector3((i % 8 - 3.5) * 9.0, 0.0, -9.0 * (1 + i / 8))
		var blast := AerialExplosionVfx.new()
		view.add_child(blast)
		blast.position = point
		blast.configure(drone, RocketBlast.DRONE_IMPACT_SCALE, 0.0, true, 0.0)
		_fail_unless(blast._mesh.visible, "Light limits must preserve every fireball")
	var lights := view.find_children("*", "OmniLight3D", true, false)
	_fail_unless(lights.size() == DebrisBudget.ExplosionLights.LIMIT, "Missile volley exceeded the light budget")
	budget.reset()
	for flash in lights:
		_fail_unless(not flash.visible and not flash.is_processing(), "Reset left a live flash")
	view.free()


func _verify_preset() -> void:
	_fail_unless(DefaultPreset != null, "Default aerial explosion preset should load")
	_fail_unless(DefaultPreset.frame_count == 47, "Player preset should define 47 frames")
	_fail_unless(
		DefaultPreset.color_prefix == "aerial_explode_2_v001_frame_",
		"Player preset should use aerial_explode_2_v001 flipbook"
	)
	_fail_unless(DefaultPreset.color_frame_offset == 1, "Player preset should start at frame 0001")
	_fail_unless(
		is_equal_approx(DefaultPreset.fps, 24.0),
		"Player preset should play at 24 fps (got %s)" % DefaultPreset.fps
	)
	var colors := VfxFlipbookScript.load_texture_sequence(
		DefaultPreset.texture_dir,
		DefaultPreset.color_prefix,
		DefaultPreset.frame_count,
		DefaultPreset.color_frame_offset
	)
	_fail_unless(colors.size() == 47, "Color sequence should load 47 frames (got %d)" % colors.size())
	var drone_colors := VfxFlipbookScript.load_texture_sequence(
		DroneExplosionPreset.texture_dir,
		DroneExplosionPreset.color_prefix,
		DroneExplosionPreset.frame_count,
		DroneExplosionPreset.color_frame_offset
	)
	_fail_unless(is_same(drone_colors, colors), "Drone and player missiles should reuse the cached explosion")
	var player_fire := RocketBlast.explosion_preset()
	var drone_fire := RocketBlast.explosion_preset(DroneExplosionPreset)
	# Allow for half a snapped sample at the smallest cropped grid (32 cells).
	var span: float = player_fire.material.get_shader_parameter(&"visible_span")
	var margin := 0.5 * (1.0 - span) + 0.5 / 32.0
	var safe := Rect2(Vector2.ONE * margin, Vector2.ONE * (1.0 - 2.0 * margin))
	for i in player_fire.frame_count:
		var frame := Image.new()
		var path := colors[i].resource_path
		var loaded := frame.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) == OK
		_fail_unless(loaded, "Cannot check explosion frame " + path)
		if loaded:
			var rect := frame.get_used_rect()
			var size := Vector2(frame.get_size())
			_fail_unless(not rect.has_area() or safe.encloses(Rect2(Vector2(rect.position) / size, Vector2(rect.size) / size)),
					"Missile crop would cut visible pixels in " + path)
	for preset in [player_fire, drone_fire]:
		_fail_unless(is_equal_approx(preset.material.get_shader_parameter(&"visible_span"), 0.60),
				"Missile fire should skip the empty margins")
		_fail_unless(preset.material.get_shader_parameter(&"fire_only") == true,
				"Missiles should leave the smoke to the moving plume")
		_fail_unless(preset.frame_count == 16 and not preset.spawn_ground_sand,
				"Missiles should stop on the first cold frame and use a single sand wave")
	_fail_unless(drone_fire.spark_color == DroneExplosionPreset.spark_color,
			"Shared fireball must preserve the drone's cooler sparks")
	_fail_unless(is_equal_approx(player_fire.spark_length_mult, 1.0)
			and is_equal_approx(player_fire.material.get_shader_parameter(&"camera_fade_distance"), 6.5)
			and is_equal_approx(player_fire.light_range_m, 17.0),
			"Drone tuning must not change the player's homing missile preset")
	_fail_unless(DefaultPreset.material.get_shader_parameter(&"fire_only") != true,
			"Other explosions should retain the full Blender smoke")
	_fail_unless(
		DefaultPreset.material != null,
		"Default preset should reference an editable aerial explosion material"
	)
	_fail_unless(
		DefaultPreset.material is ShaderMaterial,
		"Default preset material should be ShaderMaterial"
	)

	var player_rocket_source := FileAccess.get_file_as_string("res://scripts/weapons/rocket_missile.gd")
	_fail_unless(
		player_rocket_source.find("AerialExplosionVfxScript.spawn") != -1,
		"Player RocketMissile should spawn aerial explosion VFX"
	)
	_fail_unless(
		player_rocket_source.find("_dir") != -1
		and player_rocket_source.find("AerialExplosionVfxScript.spawn") != -1,
		"Player RocketMissile should pass travel direction into explosion spawn"
	)
	_fail_unless(
		player_rocket_source.find("AerialExplosionVfxScript.spawn") != -1
		and player_rocket_source.find("pill") != -1,
		"Player RocketMissile should pass hit body into explosion spawn for burn policy"
	)

	var rifle_source := FileAccess.get_file_as_string("res://scripts/weapons/rifle_bullet.gd")
	_fail_unless(
		rifle_source.find("KillSparks.spawn") != -1,
		"RifleBullet should keep KillSparks for non-drone lethal kills"
	)

	var shotgun_source := FileAccess.get_file_as_string("res://scripts/weapons/auto_shotgun.gd")
	_fail_unless(
		shotgun_source.find("KillSparks.spawn") != -1,
		"AutoShotgun should keep KillSparks for non-drone lethal kills"
	)

	var vfx_source := FileAccess.get_file_as_string("res://scripts/vfx/aerial_explosion_vfx.gd")
	_fail_unless(
		vfx_source.find("duplicate_material") != -1,
		"Aerial explosion VFX should duplicate preset material so edits are respected"
	)
	_fail_unless(
		vfx_source.find("ShaderMaterial") != -1,
		"Aerial explosion VFX should use ShaderMaterial"
	)
	_fail_unless(
		vfx_source.find("_build_billboard_mesh") != -1,
		"Aerial explosion VFX should build a camera-facing billboard mesh"
	)
	_fail_unless(
		vfx_source.find("_billboard_mesh") != -1,
		"Aerial explosion VFX should billboard toward the camera"
	)
	_fail_unless(
		vfx_source.find("basis_for_impact_dir") == -1,
		"Aerial explosion flipbook should not rotate with impact direction"
	)
	_fail_unless(
		vfx_source.find("normal_prefix") == -1,
		"Aerial explosion VFX should not load normal flipbook frames"
	)
	_fail_unless(
		vfx_source.find("_maybe_spawn_ground_sand") != -1,
		"Aerial explosion VFX should spawn ground sand when near terrain"
	)
	_fail_unless(
		vfx_source.find("_maybe_spawn_ground_burn_decal") != -1,
		"Aerial explosion VFX should spawn ground burn decals when near terrain"
	)
	_fail_unless(
		vfx_source.find("should_spawn_ground_burn") != -1,
		"Aerial explosion VFX should centralize ground burn eligibility"
	)
	_fail_unless(DefaultPreset.spawn_ground_burn_decal, "Default preset should enable ground burn decals")
	_fail_unless(DroneExplosionPreset.spawn_ground_burn_decal, "Drone preset should enable ground burn decals")
	_fail_unless(
		DefaultPreset.ground_burn_albedo != null,
		"Default preset should reference burnt ground albedo"
	)
	var sand_before_configure := vfx_source.find("_maybe_spawn_ground_sand")
	var burn_before_configure := vfx_source.find("_maybe_spawn_ground_burn_decal")
	var configure_call := vfx_source.find("fx.configure")
	_fail_unless(
		sand_before_configure != -1
		and configure_call != -1
		and sand_before_configure < configure_call,
		"Ground sand should spawn before explosion configure to avoid late puff"
	)
	_fail_unless(
		burn_before_configure != -1
		and configure_call != -1
		and burn_before_configure < configure_call,
		"Ground burn decal should spawn before explosion configure"
	)
	_fail_unless(
		vfx_source.find("_maybe_spawn_impact_sparks") != -1,
		"Aerial explosion VFX should spawn impact sparks from preset"
	)
	var sparks_before_configure := vfx_source.find("_maybe_spawn_impact_sparks")
	_fail_unless(
		sparks_before_configure != -1
		and configure_call != -1
		and sparks_before_configure < configure_call,
		"Impact sparks should spawn before explosion configure"
	)
	_fail_unless(
		not DefaultPreset.spawn_ground_sand,
		"Player rocket preset should disable ground sand bursts"
	)
	_fail_unless(DefaultPreset.spawn_sparks, "Player preset should enable impact sparks")
	_fail_unless(DefaultPreset.spark_count > 0, "Player preset should define spark count")
	_fail_unless(DroneExplosionPreset.spawn_sparks, "Drone preset should enable impact sparks")
	_fail_unless(
		DroneExplosionPreset.spark_color.b > DroneExplosionPreset.spark_color.r,
		"Drone explosion sparks should read cooler than player sparks"
	)

	var drone_rocket_source := FileAccess.get_file_as_string("res://scripts/enemies/drone_rocket.gd")
	_fail_unless(
		drone_rocket_source.find("AerialExplosionVfxScript.spawn") != -1,
		"DroneRocket should spawn aerial explosion VFX"
	)
	_fail_unless(
		drone_rocket_source.find("_dir") != -1,
		"DroneRocket should pass travel direction into explosion spawn"
	)


func _verify_shader() -> void:
	var text := FileAccess.get_file_as_string(ExplosionShaderPath)
	_fail_unless(text.find("col.a") != -1, "Explosion shader should use PNG alpha (col.a)")
	_fail_unless(
		text.find("filter_nearest") != -1,
		"Explosion shader should sample flipbook with nearest filtering"
	)
	_fail_unless(
		text.find("ALPHA = max(col.r") == -1,
		"Explosion shader should not derive alpha from RGB brightness"
	)
	_fail_unless(
		text.find("smoothstep") != -1,
		"Explosion shader should gate emission to hot fire pixels"
	)
	_fail_unless(
		text.find("blend_mix") != -1,
		"Explosion shader should alpha-composite smoke with blend_mix"
	)
	_fail_unless(
		text.find("blend_add") == -1,
		"Explosion shader should not use additive blend (hides dark smoke)"
	)
	_fail_unless(text.find("smoke_tint") != -1, "Explosion shader should grade cold smoke pixels")
	_fail_unless(
		text.find("ALPHA = col.a * alpha_scale") != -1,
		"Explosion shader should use exported PNG alpha for opacity"
	)
	_fail_unless(
		text.find("bg_suppress") == -1,
		"Explosion shader should not plate-key transparent PNG flipbooks"
	)
	_fail_unless(
		text.find("proximity_fade_distance") != -1,
		"Explosion shader should support proximity fade like hover dust"
	)
	var material := DefaultPreset.material as ShaderMaterial
	_fail_unless(
		is_equal_approx(
			material.get_shader_parameter("proximity_fade_distance"),
			SandParticleVfxScript.PROXIMITY_FADE_DISTANCE
		),
		"Explosion editor material should keep base proximity fade distance (1.0)"
	)
	var player_fade := AerialExplosionVfxScript.proximity_fade_distance_for(DefaultPreset, 1.0)
	_fail_unless(
		is_equal_approx(player_fade, SandParticleVfxScript.PROXIMITY_FADE_DISTANCE),
		"Player explosion fade should match hover dust at reference size (got %.3f)" % player_fade
	)
	var drone_fade := AerialExplosionVfxScript.proximity_fade_distance_for(DroneExplosionPreset, 4.0)
	_fail_unless(
		drone_fade > SandParticleVfxScript.PROXIMITY_FADE_DISTANCE,
		"Drone missile explosion fade should scale up with world size (got %.3f)" % drone_fade
	)
	var spawned_mat := AerialExplosionVfxScript.duplicate_material(DefaultPreset, 1.0) as ShaderMaterial
	_fail_unless(
		is_equal_approx(
			spawned_mat.get_shader_parameter("emission_strength"),
			DefaultPreset.emission_strength
		),
		"Spawned explosion material should apply preset emission_strength"
	)


func _verify_drone_kills() -> void:
	for family in [UpgradeCatalog.FAMILY_RIFLE, UpgradeCatalog.FAMILY_SHOTGUN,
			UpgradeCatalog.FAMILY_LASER, UpgradeCatalog.FAMILY_TESLA, UpgradeCatalog.FAMILY_ROCKET]:
		var world := Node3D.new()
		root.add_child(world)
		current_scene = world
		var drone := CombatDrone.new()
		world.add_child(drone)
		drone.position = Vector3(10, 8, 0)
		var origin := Vector3.UP * 8.0
		var camera := GliderCamera.new()
		world.add_child(camera)
		var player := Node3D.new()
		player.name = "Glider"
		world.add_child(player)
		player.position = origin
		match family:
			UpgradeCatalog.FAMILY_RIFLE:
				var bullet := RifleBullet.new()
				world.add_child(bullet)
				bullet.launch(origin, drone, Vector3.RIGHT, 999)
				bullet._on_body_entered(drone)
			UpgradeCatalog.FAMILY_SHOTGUN:
				var gun := AutoShotgun.new()
				var blast := ShotgunPellet.new()
				world.add_child(gun)
				world.add_child(blast)
				gun._hit_pill(origin, drone, 999, 0.0, 0.0, blast)
			UpgradeCatalog.FAMILY_ROCKET:
				var rocket := RocketMissile.new()
				world.add_child(rocket)
				rocket.launch(origin, drone, 999)
				rocket.global_position = drone.global_position
				rocket._on_body_entered(drone)
			_:
				drone.take_damage(999, Vector3.RIGHT, false, 0.0, family)
		var explosions := world.find_children("*", "AerialExplosionVfx", true, false)
		_fail_unless(not drone.is_alive() and explosions.size() == 1,
				"%s should produce exactly one fireball on a drone kill" % family)
		if explosions.size() == 1:
			var expected := RocketBlast.explosion_preset() if family == UpgradeCatalog.FAMILY_ROCKET else CombatDrone.DESTRUCTION
			_fail_unless(explosions[0]._preset == expected, "Unexpected fireball for %s" % family)
			var kick := CameraImpactShake.compute_trauma(expected.shake_strength, 10.0, expected.shake_radius_m)
			_fail_unless(kick > 0.45 and is_equal_approx(camera.get_impact_trauma(), kick),
					"%s drone kill should deliver one explosion kick at 10 m" % family)
		world.free()


func _verify_explosion_shake() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var camera := GliderCamera.new()
	world.add_child(camera)
	# With no rig, the standalone camera measures distance from the origin.
	var nearby := Vector3.RIGHT * 10.0
	var missile := RocketBlast.explosion_preset()
	var drone := RocketBlast.explosion_preset(DroneExplosionPreset)
	AerialExplosionVfxScript.spawn(self, nearby, missile)
	_fail_unless(camera.get_impact_trauma() > 0.70, "Weak homing missile impact at 10 m")
	camera.reset_follow_state()
	AerialExplosionVfxScript.spawn(self, nearby, drone)
	_fail_unless(camera.get_impact_trauma() > 0.50, "Weak drone rocket impact at 10 m")
	camera.reset_follow_state()
	AerialExplosionVfxScript.spawn_chain_flash(self, nearby)
	_fail_unless(camera.get_impact_trauma() > 0.70, "Chain reaction lost its camera kick")
	AerialExplosionVfxScript.spawn(self, Vector3.ZERO, missile)
	_fail_unless(is_equal_approx(camera.get_impact_trauma(), camera.max_impact_trauma),
			"Overlapping explosions must respect the camera shake limit")
	camera.reset_follow_state()
	AerialExplosionVfxScript.spawn(self, Vector3.RIGHT * 60.0, missile)
	_fail_unless(camera.get_impact_trauma() == 0.0, "Distant blasts should leave the camera steady")
	camera.impact_shake_enabled = false
	AerialExplosionVfxScript.spawn(self, nearby, drone)
	_fail_unless(camera.get_impact_trauma() == 0.0, "Explosions must respect the camera shake toggle")
	world.free()


func _verify_spawn() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var fx := AerialExplosionVfxScript.spawn(self, Vector3.ZERO, DefaultPreset)
	_fail_unless(fx != null, "AerialExplosionVfx.spawn should create an instance")
	await process_frame
	_fail_unless(is_instance_valid(fx), "Spawned aerial explosion should stay valid one frame")
	var billboard := fx.get_node_or_null("ExplosionBillboard") as MeshInstance3D
	_fail_unless(billboard != null, "Spawned aerial explosion should use ExplosionBillboard mesh")
	_fail_unless(billboard.mesh is QuadMesh, "Aerial explosion mesh should be a QuadMesh")
	_fail_unless(billboard.visible, "Explosion billboard mesh should be visible")
	_fail_unless(
		fx.global_basis.is_equal_approx(Basis.IDENTITY),
		"Explosion root should stay world-aligned while the quad billboards"
	)
	var expected_scale := AerialExplosionVfxScript.mesh_uniform_scale_for(DefaultPreset, 1.0)
	_fail_unless(
		is_equal_approx(billboard.scale.x, expected_scale),
		"Explosion billboard scale should match world_scale (got %.3f, expected %.3f)"
		% [billboard.scale.x, expected_scale]
	)
	var directed := AerialExplosionVfxScript.spawn(
		self,
		Vector3(4.0, 0.0, 0.0),
		DefaultPreset,
		1.0,
		null,
		Vector3(1.0, 0.0, 0.0)
	)
	_fail_unless(directed != null, "Explosion spawn with impact direction should succeed")
	await process_frame
	_fail_unless(
		directed.global_basis.is_equal_approx(Basis.IDENTITY),
		"Impact direction should orient sparks only, not the flipbook root"
	)
	directed.queue_free()
	var spark_fx := ExplosionSparkVfxScript.spawn_from_preset(self, Vector3(2.0, 0.0, 0.0), DefaultPreset)
	_fail_unless(spark_fx != null, "ExplosionSparkVfx should spawn for enabled preset")
	await process_frame
	var spark_burst := spark_fx.get_node_or_null("ExplosionSparkBurst") as GPUParticles3D
	_fail_unless(spark_burst != null, "Explosion spark wrapper should contain GPUParticles3D burst")
	_fail_unless(
		spark_burst.amount == DefaultPreset.spark_count,
		"Explosion spark amount should match preset (got %d)" % spark_burst.amount
	)
	fx.queue_free()
	spark_fx.queue_free()

	var high_clearance := AerialExplosionVfxScript.ground_clearance_m(Vector3(0.0, 50.0, 0.0), null, self)
	_fail_unless(
		high_clearance == INF or high_clearance > DefaultPreset.ground_sand_max_clearance_m,
		"Ground clearance helper should report far explosions as above sand threshold"
	)
	_fail_unless(
		not AerialExplosionVfxScript.should_spawn_ground_burn(DefaultPreset, high_clearance),
		"High-air explosions should skip ground burn decals"
	)
	_fail_unless(
		AerialExplosionVfxScript.should_spawn_ground_burn(DefaultPreset, 0.5),
		"Near-ground explosions should qualify for burn decals"
	)
	var burn_count_before := _count_ground_burn_decals(world)
	var burn_decal := GroundBurnDecalVfxScript.spawn_from_preset(
		self,
		Vector3(2.0, 0.0, 0.0),
		DefaultPreset
	)
	_fail_unless(burn_decal != null, "Ground burn decal spawn should return an instance")
	await process_frame
	_fail_unless(
		_count_ground_burn_decals(world) > burn_count_before,
		"Ground burn decal spawn should create a GroundBurnDecal node"
	)
	var burn_mesh := burn_decal.get_node_or_null("GroundBurnMesh") as MeshInstance3D
	_fail_unless(burn_mesh != null, "Ground burn decal should include a GroundBurnMesh")
	_fail_unless(burn_mesh.mesh != null, "Ground burn decal should assign a mesh")


func _count_ground_burn_decals(root: Node) -> int:
	var count := 0
	for child in root.get_children():
		if child.name == "GroundBurnDecal":
			count += 1
	return count


func _fail_unless(condition: bool, message: String) -> void:
	if condition:
		return
	_failed = true
	push_error(message)
	quit(1)
