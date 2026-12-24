extends SceneTree

const GLIDER := preload("res://scenes/player/glider.tscn")
const TOWER_MENU := preload("res://scenes/ui/upgrade_tower_menu.tscn")
const Sand := preload("res://scripts/player/glider_sand.gd")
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
	var board := model.get_node("GliderBoard") as MeshInstance3D
	var mast := model.get_node("SailPivot/MastBase") as MeshInstance3D
	var panel := mast.get_node("SailDeployRig/Skeleton3D/Solar Panel") as MeshInstance3D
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
		_check(mat.get_shader_parameter("sand_texture") == Sand.GROUND.albedo_texture and
				mat.get_shader_parameter("sand_tint") == Sand.GROUND.albedo_color,
				"Deposits must use the terrain colour")
	_check(coat._exposure == 0.0 and coat._sail_exposure == 0.0, "Spawn clean")
	player.velocity = cruise
	coat._physics_process(0.10)
	_check(coat._exposure == 0.0, "Do not update uniforms every frame")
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
	player.set_piloted(false)
	coat._physics_process(20.0)
	_check(coat._exposure == after_impact, "No exposure while unpiloted")
	player.set_piloted(true)
	player.end_run("death")
	coat._physics_process(20.0)
	_check(coat._exposure == after_impact, "Stop accumulating after death")
	var death := player.get_node("PlayerDeathSequence") as PlayerDeathSequence
	death._physics_process(0.5)
	var detached := death._ragdoll.get_simulation_skeleton().get_node("Body") as MeshInstance3D
	_check(detached.get_active_material(0) == body.get_active_material(0), "Retain coating on detachment")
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
	menu.queue_free()
	tower.queue_free()
	clock.queue_free()
	rig.queue_free()
	await process_frame
	if not _failed:
		print("Glider sand verification passed.")
	quit(1 if _failed else 0)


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
	# The irregular edge reaches up to 6% beyond the nominal radius.
	_check(dune.reach > 2.4 and dune.reach < 2.55, "Lightest heavy landing radius")
	player._state = GliderPlayer.State.GLIDING
	player.velocity = Vector3(24, -12, 0)
	player._try_touchdown()
	_check(dune.reach > 4.0 and dune.reach < 4.25 and wave.get_instance_shader_parameter(&"strength") > strength,
			"A harder landing should spread farther and lift more sand")
	if DisplayServer.get_name() != "headless":
		var spoke := wave.multimesh.get_instance_custom_data(3)
		_check(is_equal_approx(spoke.b, dune.sample_height(spoke.r * 0.5, spoke.g * 0.5) - 2.0)
				and is_equal_approx(spoke.a, dune.sample_height(spoke.r, spoke.g) - 2.0),
				"Wave must sample the dune at half and full radius")
	player.global_position += Vector3(8, 2, 0)
	player._update_landing_feedback(0.35)
	_check(wave.global_position.is_equal_approx(Vector3(0, 2, 0)) and wave.visible,
			"The wave should stay on the dune as the glider moves away")
	player._update_landing_feedback(0.26)
	_check(not wave.visible, "Expired waves must disappear")
	player._state = GliderPlayer.State.GLIDING
	player.global_position = Vector3(0, 2.8, 0)
	player.velocity = Vector3(10, -6, 0)
	player._try_touchdown()
	_check(wave.visible, "The next heavy landing should reuse the wave")
	player.set_piloted(false)
	_check(not wave.visible, "Leaving the board must not freeze the wave on the dune")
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
