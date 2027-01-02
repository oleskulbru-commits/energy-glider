extends SceneTree

const GLIDER := preload("res://scenes/player/glider.tscn")
const TOWER_MENU := preload("res://scenes/ui/upgrade_tower_menu.tscn")
const Sand := preload("res://scripts/player/glider_sand.gd")
const DuneSurface := preload("res://scripts/materials/dune_surface.gd")
const MODEL := ^"Visual/GliderSkin/Model/GliderRoot"
var _failed := false


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _run() -> void:
	_verify_landing_wave()
	var still := Vector3.ZERO
	var cruise := Vector3.FORWARD * GliderPhysics.FLAT_MAX_SPEED
	var low := GliderPhysics.BASE_HEIGHT
	var wind := Vector3.BACK * 8.0
	_check(is_equal_approx(Sand.exposure_rate(cruise, still, low), 1.0), "Cruise time calibration")
	_check(Sand.exposure_rate(cruise * 1.3, still, low) > 1.0, "Boost should accelerate buildup")
	_check(Sand.exposure_rate(cruise, wind, low) > Sand.exposure_rate(cruise, -wind, low),
			"Headwinds should increase relative exposure")
	_check(Sand.exposure_rate(cruise, wind, 10.0) < 0.2, "High flight should limit buildup")
	_check(Sand.exposure_rate(still, wind, low) > 0.0, "Ambient dust should settle at rest")

	var clock := DayNightCycle.new()
	root.add_child(clock)
	var rig := PlayerRig.new()
	var player := GLIDER.instantiate() as GliderPlayer
	var controls := GliderInput.new()
	controls.name = "GliderInput"
	player.add_child(controls)
	rig.add_child(player)
	root.add_child(rig)
	var coat := player.get_node("SandAccumulation") as Sand
	var model := player.get_node(MODEL)
	var hero := model.get_node("Hero_Rig/Skeleton3D")
	var body := hero.get_node("Body") as MeshInstance3D
	var goggles := hero.get_node("mixamorig_Head/Goggles") as MeshInstance3D
	var lenses := goggles.get_node("Lenses") as MeshInstance3D
	var glass := lenses.get_active_material(0) as ShaderMaterial
	_check(glass.resource_local_to_scene and glass in coat._gear, "Keep lens exposure local to each rider")
	_check(glass.shader == preload("res://shaders/glider_goggles.gdshader") and lenses.material_overlay == null,
			"Keep the menu sunset off the riding goggles")
	_check(lenses.mesh.get_surface_count() == 1 and glass.next_pass == null and
			lenses.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			"Render both lenses together without extra passes or shadows")
	var board := model.get_node("GliderBoard") as MeshInstance3D
	var mast := model.get_node("SailPivot/MastBase") as MeshInstance3D
	var panel := mast.get_node("SailDeployRig/Skeleton3D/Solar Panel") as MeshInstance3D
	var jacket := body.get_active_material(0) as ShaderMaterial
	_check((body.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_TEX_UV2) != 0
			and body.mesh.surface_get_material(0).detail_albedo == Sand.SLEEVE
			and jacket.get_shader_parameter(&"sleeve_ink") == Sand.SLEEVE,
			"Keep the shoulder markings attached to the skinned jacket")
	var rim := goggles.get_active_material(0) as ShaderMaterial
	_check(rim.get_shader_parameter(&"portrait_finish") != true,
			"Keep the portrait finish off the gameplay goggle frame")
	var rim_source := preload("res://assets/materials/rider_goggles.res") as StandardMaterial3D
	_check(rim.shader == Sand.FRAME and goggles.mesh.get_surface_count() == 1
			and (goggles.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_COLOR) != 0
			and (goggles.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_TEX_UV2) != 0,
			"Pack the frame and its fittings together, separate from the glass")
	_check(rim.get_shader_parameter(&"base_map") == rim_source.albedo_texture
			and rim.get_shader_parameter(&"orm_map") == rim_source.roughness_texture
			and rim.get_shader_parameter(&"normal_map") == rim_source.normal_texture,
			"Keep the rider's painted colour, roughness and normal maps on the graphite frame")
	_check(mast.get_active_material(0).shader == Sand.MAST and panel.get_active_material(0).shader == Sand.PANEL,
			"Keep the mast and the moving film on their own finishes")
	for film_mesh: Mesh in [panel.mesh, Sand.SailWind.OPEN]:
		_check((film_mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_TEX_UV2) != 0,
				"Keep the sail binding in the same coordinates while deploying")
	for mesh: MeshInstance3D in [body, board, mast, panel]:
		var source := mesh.mesh.surface_get_material(0) as StandardMaterial3D
		var mat := mesh.get_active_material(0) as ShaderMaterial
		_check(mat != null and mat.next_pass == null and mesh.material_overlay == null,
				"Use a single pass on %s" % mesh.name)
		_check(mat.get_shader_parameter("base_map") == source.albedo_texture and
				mat.get_shader_parameter("normal_map") == source.normal_texture and
				mat.get_shader_parameter("sand_mask") is Texture2D, "Retain skin maps on %s" % mesh.name)
		var mask := mat.get_shader_parameter("sand_mask") as Texture2D
		var lod := int(mat.get_shader_parameter("sand_mask_lod"))
		_check(mask.get_width() >> lod == source.albedo_texture.get_width(),
				"Match deposit resolution to the skin on %s" % mesh.name)
	var terrain := DuneSurface.new(Sand.GROUND, 7241).material
	for mat in coat._gear + coat._sail:
		_check(mat.get_shader_parameter("sand_texture") == terrain.get_shader_parameter("sand") and
				mat.get_shader_parameter("sand_tint") == terrain.get_shader_parameter("sand_tint"),
				"Deposits must use the rendered dune colour on %s" % mat.shader.resource_path)
	_check(coat._exposure == 0.0 and coat._sail_exposure == 0.0, "Spawn clean")
	_verify_wind(coat, hero, player)
	_verify_sail(coat, mast, panel)
	player.velocity = cruise
	coat._physics_process(0.10)
	_check(coat._exposure == 0.0 and coat._motion._flow.z > 0.0, "Wind must respond between sand samples")
	coat._physics_process(0.15)
	_check(coat._exposure > 0.0 and coat._sail_exposure < coat._exposure, "Shelter the folded sail")
	player.clear_accumulated_sand()
	player.velocity = cruise
	controls.set_sail_deployed(true)
	coat._physics_process(coat.cruise_minutes * 30.0)
	for mat in coat._gear + coat._sail:
		_check(is_equal_approx(mat.get_shader_parameter("exposure"), 0.5), "Half a run with sail up")
	player.landed.emit(2.0)
	_check(is_equal_approx(coat._exposure, 0.5), "Gentle touchdowns should add no extra sand")
	player.landed.emit(12.0)
	var after_impact := coat._exposure
	_check(after_impact > 0.5, "Hard landings should leave more sand")
	coat._sail_motion.advance(0.1, Vector3.RIGHT, 1.0)
	player.set_piloted(false)
	coat._physics_process(20.0)
	_check(coat._exposure == after_impact, "No exposure while unpiloted")
	_check(panel.mesh != Sand.SailWind.OPEN, "Unpiloted sail kept the flexible mesh")
	player.set_piloted(true)
	coat._sail_motion.advance(0.1, Vector3.RIGHT, 1.0)
	player.end_run("death")
	_check(panel.mesh != Sand.SailWind.OPEN, "Death retract must release sail pressure immediately")
	_check(coat._motion._flow.is_zero_approx() and coat._motion._bun.is_zero_approx(),
			"Do not leave wind offsets on the detached rider")
	coat._physics_process(20.0)
	_check(coat._exposure == after_impact, "Stop accumulating after death")
	var death := player.get_node("PlayerDeathSequence") as PlayerDeathSequence
	death._physics_process(0.5)
	var detached := death._ragdoll.get_simulation_skeleton().get_node("Body") as MeshInstance3D
	_check(detached.mesh == body.mesh and detached.get_active_material(0) == jacket,
			"Retain the shoulder markings and coating on detachment")
	var frame := death._ragdoll.get_simulation_skeleton().get_node("mixamorig_Head/Goggles") as MeshInstance3D
	var inserts := frame.get_node("Lenses") as MeshInstance3D
	_check(frame.mesh == goggles.mesh and frame.transform.is_equal_approx(goggles.transform) and inserts.mesh == lenses.mesh,
			"Keep the fitted lenses clear of the brow on detachment")
	_check(is_equal_approx(inserts.get_active_material(0).get_shader_parameter("exposure"), after_impact),
			"Retain sand on the detached rider's lenses")
	player.reset_for_respawn()
	clock.skip_to_dawn()
	for mat in coat._gear + coat._sail:
		_check(is_equal_approx(mat.get_shader_parameter("exposure"), after_impact),
				"Retry should retain the sand on every surface")
	clock.time_normalized = 0.999
	clock._process(1.0)
	_check(clock.time_normalized < 0.01 and coat._exposure == after_impact,
			"Natural sunrise should retain sand")
	var tower := UpgradeTower.new()
	tower.tower_index = 1
	root.add_child(tower)
	var menu := TOWER_MENU.instantiate() as UpgradeTowerMenu
	root.add_child(menu)
	menu.open_for(tower, null, rig)
	menu._on_keep_pressed()
	_check(not menu.is_open() and coat._exposure == after_impact, "Keep Going must retain sand")
	menu.open_for(tower, null, rig)
	menu._on_wait_pressed()
	_check(not menu.is_open() and coat._exposure == 0.0 and coat._sail_exposure == 0.0,
			"Wait until dawn should reset both exposure counters")
	for mat in coat._gear + coat._sail:
		_check(mat.get_shader_parameter("exposure") == 0.0, "Rest should clean all surfaces")
	coat._deposit(10000.0)
	_check(coat._sail_exposure == 1.0 and coat._exposure == 1.0, "Clamp at full exposure")
	player.velocity = cruise
	coat._physics_process(0.1)
	_check(coat._motion._flow.z > 0.0, "Sand saturation stopped wind motion")
	player.teleport_to(player.global_position, 0.0)
	_check(coat._motion._flow.is_zero_approx() and coat._exposure == 1.0, "Teleport must only clear motion")
	menu.queue_free()
	tower.queue_free()
	clock.queue_free()
	rig.queue_free()
	await process_frame
	if not _failed:
		print("Glider sand verification passed.")
	quit(1 if _failed else 0)


func _verify_sail(coat: Sand, mast: MeshInstance3D, panel: MeshInstance3D) -> void:
	var sail := coat._sail_motion
	var folded := panel.mesh
	var skin := panel.skin
	var pose := mast.transform
	var film := panel.get_active_material(0) as ShaderMaterial
	var across := panel.global_basis.z.normalized() * 0.7
	var dt := 1.0 / 60.0
	sail.advance(dt, across, 0.70)
	_check(panel.mesh == folded and film.get_shader_parameter(&"sail_wind") == Vector3.ZERO,
			"Keep the authored panel while unfolding")
	for i in 40:
		sail.advance(dt, across, 1.0)
	var filled: Vector3 = film.get_shader_parameter(&"sail_wind")
	_check(panel.mesh == Sand.SailWind.OPEN and panel.mesh.surface_get_array_len(0) > folded.surface_get_array_len(0)
			and panel.mesh.surface_get_format(0) & Mesh.ARRAY_FORMAT_TEX_UV2, "Open sail needs anchored fabric")
	_check(filled.x > 0.05 and filled.y > 0.022 and filled.y < 0.035,
			"Cruising crosswind should bow the sail and ripple the edge by a few centimetres")
	coat.set_damage_fraction(0.6)
	coat._deposit(25.0)
	sail.advance(dt, -across, 1.0)
	_check(film.get_shader_parameter(&"sail_wind").x > 0.0, "Reversing wind snapped the sail")
	for i in 40:
		sail.advance(dt, -across, 1.0)
	var reversed: Vector3 = film.get_shader_parameter(&"sail_wind")
	_check(reversed.x < -0.02 and reversed.z > filled.z, "Sail did not refill from the opposite side")
	_check(panel.get_active_material(0) == film and is_equal_approx(film.get_shader_parameter(&"damage"), 0.6)
			and film.get_shader_parameter(&"exposure") > 0.0, "Moving fabric lost its tears or sand")
	sail.advance(dt, -across, 0.5)
	_check(panel.mesh == folded and panel.skin == skin and panel.get_active_material(0) == film
			and film.get_shader_parameter(&"sail_wind") == Vector3.ZERO and mast.transform == pose,
			"Folding must restore the original panel and retain the rig and coating")
	coat.clear()
	coat.set_damage_fraction(0.0)


func _verify_wind(coat: Sand, hero: Skeleton3D, player: GliderPlayer) -> void:
	var motion := coat._motion
	var head := hero.get_node("Head") as MeshInstance3D
	var skin := head.mesh.surface_get_material(0) as StandardMaterial3D
	_check(head.mesh == preload("res://resources/meshes/glider_skin/menu_head.res")
			and motion.hair.shader == Sand.RiderWind.HEAD_SHADER
			and motion.hair.get_shader_parameter(&"base_map") == skin.albedo_texture
			and motion.hair.get_shader_parameter(&"orm_map") == skin.roughness_texture
			and motion.hair.get_shader_parameter(&"normal_map") == skin.normal_texture,
			"Use the same baked head and stepped hair on the glider and in the menu")
	_check(motion.hair.get_shader_parameter(&"sand_mask") == Sand.HEAD_MASK
			and motion.hair in coat._bounce_surfaces and motion.hair in coat._gear
			and motion.hair.next_pass == null and head.material_overlay == null,
			"Keep the head's accumulated sand and reflected terrain light in one pass")
	var wisps := hero.get_node("mixamorig_Head/LooseHair") as MeshInstance3D
	_check(wisps.mesh == preload("res://resources/meshes/glider_skin/menu_wisps.res")
			and wisps.material_override == motion._strands and motion._strands.shader == Sand.RiderWind.WISP_SHADER
			and wisps.transform != Transform3D.IDENTITY, "Attach the fine loose strands to the head in bind space")
	_check(motion.jacket == hero.get_node("Body").get_active_material(0)
			and motion.hair == head.get_active_material(0)
			and motion.jacket != motion.hair, "Wind must use the worn materials")
	_check(motion.jacket.get_shader_parameter("wind_mask") == Sand.RiderWind.JACKET
			and motion.hair.get_shader_parameter("wind_mask") == Sand.RiderWind.HAIR, "Mismatched wind masks")
	var dt := 1.0 / 60.0
	var breeze := Vector3.RIGHT * 8.0
	for frame in 60:
		motion.advance(dt, breeze)
	var idle: Vector3 = motion.hair.get_shader_parameter("airflow")
	_check(idle.x > 0.1 and idle == motion.jacket.get_shader_parameter("airflow"), "Missing idle breeze")
	for frame in 60:
		motion.advance(dt, breeze, Vector3.RIGHT * 35.0, 1.0, true, true)
	var flow: Vector3 = motion.jacket.get_shader_parameter("airflow")
	_check(flow.x < -idle.x and flow.z > 0.1 and motion._lift > 0.01, "Missing relative wind, turn or lift")
	_check(wisps.material_override.get_shader_parameter("bun_offset") == motion._bun
			and motion._bun == motion.hair.get_shader_parameter("bun_offset"), "Loose hair detached from bun")
	motion.reset()
	player.landed.emit(14.0)
	motion.advance(dt, Vector3.ZERO)
	_check(motion._lift < 0.0 and motion._bun.y < 0.0, "Heavy landing should compress both springs")
	for frame in 60:
		motion.advance(dt, Vector3.ZERO)
	_check(absf(motion._lift) < 0.001 and motion._bun.length() < 0.001, "Landing failed to settle")
	coat.clear()
	motion.reset()


class Dune extends TerrainManager:
	var reach := 0.0
	var slope := 0.25

	func _ready() -> void:
		stream_chunks = false

	func sample_height(x: float, z: float) -> float:
		reach = maxf(reach, Vector2(x, z).length())
		return 2.0 + slope * x + 0.02 * z * z

	func sample_normal(_x: float, z: float, _epsilon := 1.0) -> Vector3:
		return Vector3(-slope, 1.0, -0.04 * z).normalized()


func _verify_landing_wave() -> void:
	var dune := Dune.new()
	root.add_child(dune)
	var player := GLIDER.instantiate() as GliderPlayer
	var controls := GliderInput.new()
	controls.name = "GliderInput"
	player.add_child(controls)
	player.terrain_manager_path = dune.get_path()
	root.add_child(player)
	var wave := player._landing_wave
	# The same slope is a normal touchdown downhill and a heavy one uphill.
	player._state = GliderPlayer.State.GLIDING
	player.velocity = Vector3(-8, -7, 0)
	player._try_touchdown()
	_check(player.is_grounded() and player._impact_dust.visible and not wave.visible,
			"Ordinary touchdown should keep its dust without a wave")
	player._state = GliderPlayer.State.GLIDING
	player.velocity = Vector3(6, -1, 0)
	player._try_touchdown()
	_check(player.get_landing_feedback().label == "HEAVY" and wave.visible,
			"Heavy touchdown should start a pressure wave")
	_check(is_equal_approx(wave.get_instance_shader_parameter(&"density_scale"), SandParticleVfx.rocket_wave.density)
			and not wave.get_instance_shader_parameter(&"launch"), "Use the homing missile's impact wave")
	var strength: float = wave.get_instance_shader_parameter(&"strength")
	# The outer edge is sampled in batches over the first fifth of the wave.
	player._update_landing_feedback(0.15)
	# The irregular edge reaches up to 6% beyond the nominal radius.
	_check(dune.reach > 2.4 and dune.reach < 2.55, "Lightest heavy landing radius")
	_check(wave.recovery_pressure() == 0.0, "A gentle uphill landing should not churn the hover spray")
	player._update_landing_feedback(0.46)
	_check(not wave.visible, "The light uphill wave should keep its short lifetime")
	player._state = GliderPlayer.State.GLIDING
	player.velocity = Vector3(24, -12, 0)
	player._try_touchdown()
	player._update_landing_feedback(0.15)
	_check(dune.reach > 4.0 and dune.reach < 4.25 and wave.get_instance_shader_parameter(&"strength") > strength,
			"A harder landing should spread farther and lift more sand")
	if DisplayServer.get_name() != "headless":
		var spoke := wave.multimesh.get_instance_custom_data(3)
		_check(is_equal_approx(spoke.b, dune.sample_height(spoke.r * 0.5, spoke.g * 0.5) - 2.0)
				and is_equal_approx(spoke.a, dune.sample_height(spoke.r, spoke.g) - 2.0),
				"Wave must sample the dune at half and full radius")
	player.global_position += Vector3(8, 2, 0)
	player._update_landing_feedback(0.20)
	_check(wave.global_position.is_equal_approx(Vector3(0, 2, 0)) and wave.visible,
			"The wave should stay on the dune as the glider moves away")
	var peak := wave.recovery_pressure()
	player._update_landing_feedback(0.26)
	_check(wave.visible and player.get_landing_feedback().timer == 0.0,
			"Heavy dust should outlast the landing grade without extending it")
	_check(wave.recovery_pressure() > 0.0 and wave.recovery_pressure() < peak,
			"Hover wash should taper as the board settles")
	_check(not wave.overlaps_launch(wave.global_position), "Lingering dust must not block a new takeoff")
	player._update_landing_feedback(0.45)
	_check(wave.visible and wave.recovery_pressure() == 0.0, "Airborne dust should outlast pad pressure")
	player._update_landing_feedback(0.15)
	_check(not wave.visible, "Expired waves must disappear")
	player._state = GliderPlayer.State.GLIDING
	player.global_position = Vector3(0, 2.8, 0)
	player.velocity = Vector3(10, -6, 0)
	player._try_touchdown()
	_check(wave.visible, "The next heavy landing should reuse the wave")
	# A drop into the canyon wash can hit hard without losing forward speed.
	dune.slope = 0.0
	player._smoothed_center_normal = Vector3.UP
	var threshold := GliderPhysics.CONTACT_DAMAGE_SPEED_SOFT
	for approach: float in [threshold - 0.1, threshold, 18.9]:
		player._state = GliderPlayer.State.GLIDING
		player.velocity = Vector3(30, -approach, 0)
		player._try_touchdown()
		_check(wave.visible == (approach >= threshold), "Flat landing ring at %.1f m/s" % approach)
		_check(player.is_grounded() and is_equal_approx(player.velocity.x, 30.0)
				and player.get_landing_feedback().label.is_empty(), "Ring changed the flat landing result")
		player._update_landing_feedback(0.2)
		if approach >= threshold:
			_check(wave.visible and wave.get_instance_shader_parameter(&"seconds") > 0.0,
					"Flat landing wave must expand without a HUD grade")
		if approach == threshold:
			player._update_landing_feedback(0.5)
			_check(wave.visible and wave.recovery_pressure() > 0.0, "Hard flat impact should keep lifting sand")
			player._update_landing_feedback(0.51)
			_check(not wave.visible, "Flat landing wave must expire without a HUD grade")
	player.set_piloted(false)
	_check(not wave.visible and wave.recovery_pressure() == 0.0, "Leaving the board should stop both landing effects")
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	GameSettings.preferences.reduced = false
	wave.play_landing(Vector3.ZERO, dune, 18.9, 0.0)
	wave.advance(0.3)
	var full_pressure := wave.recovery_pressure()
	GameSettings.preferences.reduced = true
	wave.play_landing(Vector3.ZERO, dune, 18.9, 0.0)
	wave.advance(0.3)
	_check(full_pressure > 0.0 and is_equal_approx(wave.recovery_pressure(), full_pressure * 0.5),
			"Reduced effects should halve the recovery spray")
	GameSettings.preferences.reduced = reduced
	player.teleport_to(Vector3.RIGHT * 40.0, 0.0)
	_check(not wave.visible and wave.recovery_pressure() == 0.0, "Teleport carried landing dust to a new surface")
	# With zero yaw the two spokes along X reach exactly the nominal radius.
	dune.slope = 2.0
	for radius: float in [2.4, 4.0]:
		var approach := 3.0 if radius == 2.4 else 14.0
		wave.play_landing(Vector3.ZERO, dune, approach, 0.0)
		var bounds := wave.global_transform * wave.multimesh.custom_aabb
		for x: float in [-radius, radius]:
			_check(bounds.has_point(Vector3(x, dune.sample_height(x, 0.0), 0.0)),
					"Landing wave culling must include the dune at x = %.1f" % x)
	player.free()
	dune.free()
