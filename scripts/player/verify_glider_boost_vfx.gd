extends SceneTree

const GliderBoostVfxScript = preload("res://scripts/player/glider_boost_vfx.gd")
const GliderThrusterVfxScript = preload("res://scripts/player/glider_thruster_vfx.gd")
const GliderVfxFadeEnvelopeScript = preload("res://scripts/player/glider_vfx_fade.gd")
const GliderSkinScene = preload("res://scenes/player/the_glider_skin.tscn")

const BOOST_VFX_PATH := "Model/GliderRoot/GliderBoard/ThrusterSocket/BoostVfxPivot/BoostVfx"
const THRUSTER_VFX_PATH := "Model/GliderRoot/GliderBoard/ThrusterSocket/ThrusterVfxPivot/ThrusterVfx"
const THRUSTER_ORB_PATH := (
	"Model/GliderRoot/GliderBoard/ThrusterSocket/ThrusterVfxPivot/ThrusterVfx/OrbMesh2"
)
const THRUSTER_TORUS_PATH := (
	"Model/GliderRoot/GliderBoard/ThrusterSocket/Thruster_Torus"
)
const PHASE_OFF := GliderBoostVfxScript.Phase.OFF
const PHASE_START := GliderBoostVfxScript.Phase.START
const PHASE_LOOP := GliderBoostVfxScript.Phase.LOOP
const PHASE_END := GliderBoostVfxScript.Phase.END


class Dune extends TerrainManager:
	var deck := false
	var probes := 0

	func _ready() -> void:
		stream_chunks = false

	func sample_height(x: float, _z: float) -> float:
		probes += 1
		return 2.0 + 0.25 * x

	func sample_normal(_x: float, _z: float, _epsilon := 1.0) -> Vector3:
		return Vector3(-0.25, 1.0, 0.0).normalized()

	func on_home_deck(_point: Vector3) -> bool:
		return deck


func _fail_unless(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		quit(1)


func _init() -> void:
	call_deferred("_run_tests")


func _await_fade_in(vfx: GliderBoostVfxScript) -> void:
	var deadline := Time.get_ticks_msec() + int((GliderVfxFadeEnvelopeScript.DEFAULT_FADE_IN + 0.05) * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if vfx.get_presentation() > 0.95:
			return
	_fail_unless(
		vfx.get_presentation() > 0.95,
		"Boost presentation should reach full strength after fade-in (got %.3f)"
		% vfx.get_presentation()
	)


func _await_fade_out(vfx: GliderBoostVfxScript) -> void:
	var deadline := Time.get_ticks_msec() + int((GliderVfxFadeEnvelopeScript.DEFAULT_FADE_OUT + 0.05) * 1000.0)
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if vfx.get_presentation() <= GliderVfxFadeEnvelopeScript.VISIBILITY_THRESHOLD:
			return
	_fail_unless(
		vfx.get_presentation() <= GliderVfxFadeEnvelopeScript.VISIBILITY_THRESHOLD,
		"Boost presentation should fade out before hiding (got %.3f)"
		% vfx.get_presentation()
	)


func _assert_flame_transitions(vfx: GliderBoostVfxScript) -> void:
	var flame := vfx.get_target_mesh()
	var material := vfx.get_material_override()
	var shell := flame.mesh as CylinderMesh
	_fail_unless(shell != null and shell.cap_top and shell.cap_bottom and is_equal_approx(shell.height, 1.0),
		"Boost needs a closed cross-section along the unit nozzle axis")
	_fail_unless(flame.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Boost should cast no shadows")
	_fail_unless(material.shader == preload("res://shaders/glider_boost_flame.gdshader"), "Unexpected boost shader")
	_fail_unless(material.shader.code.contains("blend_add"), "Boost should use additive blending")

	var other := GliderSkinScene.instantiate()
	var other_mesh := other.get_node(BOOST_VFX_PATH + "/BoostFlame") as MeshInstance3D
	_fail_unless(other_mesh.material_override != material, "Boost playback must be local to each glider")
	other.free()

	# Step a tap and immediate re-boost without relying on the monitor refresh rate.
	var reduced: bool = GameSettings.preferences.get("reduced", false)
	GameSettings.preferences.reduced = false
	vfx.debug_simulate_boost_only()
	vfx._process(0.09)
	var drive: Vector4 = material.get_shader_parameter(&"drive")
	_fail_unless(drive.x > 0.8 and drive.x < 1.0 and drive.y > 0.9, "Ignition should surge in the first 100 ms")
	_fail_unless(is_equal_approx(material.get_shader_parameter(&"instability"), 1.0),
		"Full effects should enable the sustained pressure waves")
	vfx._process(0.22)
	drive = material.get_shader_parameter(&"drive")
	_fail_unless(drive.x == 1.0 and drive.y == 0.0 and drive.z == 1.0, "Boost should settle at full power")
	vfx.debug_simulate_boost_release()
	vfx._process(0.09)
	drive = material.get_shader_parameter(&"drive")
	_fail_unless(flame.visible and drive.x < 0.5 and drive.y == 0.0 and drive.z > 0.0 and drive.z < 1.0,
		"Release should retract the flame and fade the light together")
	vfx.debug_simulate_boost_only()
	vfx._process(0.01)
	_fail_unless(vfx.get_phase() == PHASE_START and vfx.get_frame_index() == 0,
		"A rapid re-boost should restart the ignition clip")
	var tap: Vector4 = material.get_shader_parameter(&"drive")
	vfx.debug_simulate_boost_release()
	vfx._process(0.03)
	drive = material.get_shader_parameter(&"drive")
	_fail_unless(drive.x <= tap.x, "A tap should never jump to full extension on release")
	vfx._process(0.15)
	_fail_unless(not flame.visible and vfx.get_phase() == PHASE_OFF,
		"The flame should stop drawing when the end clip finishes")
	vfx._process(vfx.fade_out_duration)
	_assert_boost_lights_hidden(vfx)
	GameSettings.preferences.reduced = true
	vfx.debug_simulate_boost_only()
	vfx._process(0.09)
	drive = material.get_shader_parameter(&"drive")
	_fail_unless(is_equal_approx(drive.y, 0.25), "Reduced effects should soften the ignition pulse")
	vfx._process(0.30)
	_fail_unless(vfx.get_phase() == PHASE_LOOP and is_equal_approx(
		material.get_shader_parameter(&"instability"), 0.25), "Reduced effects should also soften sustained boost")
	vfx.debug_simulate_boost_release()
	vfx._process(vfx.fade_out_duration)
	GameSettings.preferences.reduced = reduced


func _assert_boost_dust() -> void:
	var dune := Dune.new()
	root.add_child(dune)
	var player := preload("res://scenes/player/glider.tscn").instantiate() as GliderPlayer
	var controls := GliderInput.new()
	controls.name = "GliderInput"
	player.add_child(controls)
	player.terrain_manager_path = dune.get_path()
	root.add_child(player)
	player._yaw = PI * 0.5
	var dust := player.get_node("HoverDust") as HoverDust
	var wave := dust._boost_wave
	var start := player.global_position
	dune.probes = 0
	dust._physics_process(1.0 / 60.0)
	var cruise_probes := dune.probes
	dune.probes = 0
	player.boost_engaged.emit()
	dust._physics_process(1.0 / 60.0)
	_fail_unless(wave.visible and not dust._jump_wave.visible, "Low boost should kick up a single fan")
	_fail_unless(dune.probes == cruise_probes, "Boost should reuse the spray contact")
	var origin := wave.global_position
	_fail_unless(origin.x < -0.8 and is_equal_approx(origin.y, 2.0 + 0.25 * origin.x),
		"Boost dust should start behind the board on the sloping surface")
	for i in wave.multimesh.visible_instance_count:
		_fail_unless(wave._spokes[i].r < 0.0, "All boost dust should travel away from the nozzle")
	player.global_position += Vector3(3, 5, 0)
	dust._physics_process(0.1)
	_fail_unless(wave.visible and wave.global_position.is_equal_approx(origin), "Dust should stay at takeoff")
	dust._physics_process(0.3)
	_fail_unless(not wave.visible, "Boost dust should clear within 400 ms")
	player.boost_engaged.emit()
	dust._physics_process(1.0 / 60.0)
	_fail_unless(not wave.visible, "An airborne boost should not raise dust")
	player.global_position = start
	dust._physics_process(1.0 / 60.0)
	_fail_unless(not wave.visible, "An airborne boost should not replay on landing")
	dune.deck = true
	player.boost_engaged.emit()
	dust._physics_process(1.0 / 60.0)
	_fail_unless(not wave.visible, "The hangar deck should stay clean")
	player.free()
	dune.free()


func _assert_flame_views(flame: MeshInstance3D, heat: MeshInstance3D) -> void:
	# Isolate the flame so the bright nozzle orb cannot hide a missing plume.
	var view := SubViewport.new()
	view.size = Vector2i(160, 160)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var probe := MeshInstance3D.new()
	probe.mesh = flame.mesh
	probe.custom_aabb = flame.custom_aabb
	probe.material_override = flame.material_override
	view.add_child(probe)
	var camera := Camera3D.new()
	camera.fov = 38.0
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color.BLACK
	view.add_child(camera)
	for distance_m in [5.0, 2.3]:
		camera.position = Vector3.UP * distance_m
		camera.look_at(Vector3.ZERO, Vector3.FORWARD)
		await RenderingServer.frame_post_draw
		var image := view.get_texture().get_image()
		var lit := 0
		for y in range(60, 100):
			for x in range(60, 100):
				lit += int(image.get_pixel(x, y).r > 0.35)
		_fail_unless(lit >= 48, "End-on boost disappeared at %.1f m (%d lit pixels)" % [distance_m, lit])

	# From the side, a plate at the nozzle's 48 mm bore radius must
	# occlude the hot core. The jet should emerge beyond its upper edge.
	var wall := MeshInstance3D.new()
	var plate := QuadMesh.new()
	plate.size = Vector2(0.16, 0.09)
	wall.mesh = plate
	wall.position = Vector3(0.0, 0.045, 0.048)
	view.add_child(wall)
	camera.position = Vector3(0.0, 0.07, 1.2)
	camera.rotation = Vector3.ZERO
	camera.fov = 8.0
	for source: MeshInstance3D in [heat, flame]:
		var mat := source.material_override.duplicate() as ShaderMaterial
		mat.set_shader_parameter(&"drive", Vector4(1.0, 1.0, 1.0, 0.1))
		probe.mesh = source.mesh
		probe.material_override = mat
		await RenderingServer.frame_post_draw
		var image := view.get_texture().get_image()
		_fail_unless(image.get_pixel(80, 32).r > 0.2, "%s missing at nozzle exit" % source.name)
		for y in range(70, 130, 4):
			_fail_unless(image.get_pixel(80, y).r < 0.05, "%s leaking through housing" % source.name)
	view.queue_free()


func _assert_orb_tracks_boost(
	vfx: GliderBoostVfxScript,
	thruster_vfx: GliderThrusterVfxScript,
	context: String
) -> void:
	var orb_presentation := thruster_vfx.get_orb_presentation()
	_fail_unless(
		orb_presentation > 0.9,
		"%s: shared orb should track full boost presentation (got %.3f)"
		% [context, orb_presentation]
	)
	var orb_material := thruster_vfx.get_orb_material_override()
	var orb_base := thruster_vfx.get_orb_base_emission_energy()
	if orb_material != null and orb_base > 0.0:
		var emission_presentation := orb_material.emission_energy_multiplier / orb_base
		_fail_unless(
			absf(emission_presentation - vfx.get_presentation()) < 0.08,
			"%s: orb emission should scale to boost presentation (got %.3f, target %.3f)"
			% [context, emission_presentation, vfx.get_presentation()]
		)


func _assert_idle_orb(thruster_vfx: GliderThrusterVfxScript, orb: MeshInstance3D) -> void:
	_fail_unless(orb.visible, "Orb should stay visible at idle")
	var presentation := thruster_vfx.get_orb_presentation()
	_fail_unless(
		presentation > 0.45 and presentation < 0.55,
		"Idle orb should emit at half strength (got %.3f)" % presentation
	)
	var orb_material := thruster_vfx.get_orb_material_override()
	_fail_unless(orb_material != null, "Idle orb should have a material override")
	_fail_unless(
		orb_material.emission.r > 0.9 and orb_material.emission.b < 0.05,
		"Idle orb emission should be straight orange (emission=%s)" % orb_material.emission
	)
	_fail_unless(
		absf(orb.scale.x - thruster_vfx.get_orb_scene_scale()) < 0.02,
		"Idle orb should keep scene scale (got %.3f, expected %.3f)"
		% [orb.scale.x, thruster_vfx.get_orb_scene_scale()]
	)


func _assert_boost_lights_active(vfx: GliderBoostVfxScript, thruster_vfx: GliderThrusterVfxScript) -> void:
	var omni := vfx.get_omni_light()
	var base_energy := vfx.get_base_omni_energy()
	var thruster_base := thruster_vfx.get_base_omni_energy()
	var presentation := vfx.get_presentation()
	_fail_unless(omni != null, "Boost should have omni light")
	_fail_unless(base_energy > 0.0, "Boost omni should define a scene base energy")
	_fail_unless(omni.visible, "Boost omni should be visible when active")
	_fail_unless(
		absf(omni.light_energy - base_energy * presentation) < 0.08,
		"Boost omni should scale with presentation (got %.3f at p=%.3f, base=%.3f)"
		% [omni.light_energy, presentation, base_energy]
	)
	var thruster_omni := thruster_vfx.get_omni_light()
	_fail_unless(
		omni.light_energy > thruster_base * presentation * 0.5,
		"Boost omni should exceed thruster half-tier energy (got %.3f)" % omni.light_energy
	)
	_fail_unless(
		not thruster_omni.visible,
		"Thruster omni should stay off while boost is active"
	)


func _assert_boost_lights_hidden(vfx: GliderBoostVfxScript) -> void:
	var omni := vfx.get_omni_light()
	_fail_unless(omni != null, "Boost should have omni light")
	_fail_unless(not omni.visible, "Boost omni should hide when OFF"	)


func _assert_torus_matches_orb(thruster_vfx: GliderThrusterVfxScript, orb: MeshInstance3D) -> void:
	var torus := thruster_vfx.get_torus()
	_fail_unless(torus != null, "Thruster should resolve Thruster_Torus")
	_fail_unless(torus.visible, "Torus should stay visible with the orb")
	var orb_material := thruster_vfx.get_orb_material_override()
	_fail_unless(orb_material != null, "Orb should have a material override for torus sync")
	var torus_material := torus.material as StandardMaterial3D
	_fail_unless(torus_material != null, "Torus should have a scene material")
	var orb_base := thruster_vfx.get_orb_base_emission_energy()
	var torus_base := thruster_vfx.get_torus_base_emission_energy()
	_fail_unless(orb_base > 0.0 and torus_base > 0.0, "Scene orb/torus materials should define emission energy")
	var orb_presentation := orb_material.emission_energy_multiplier / orb_base
	var torus_presentation := torus_material.emission_energy_multiplier / torus_base
	_fail_unless(
		absf(orb_presentation - torus_presentation) < 0.08,
		"Torus brightness should track orb presentation (orb=%.3f, torus=%.3f)"
		% [orb_presentation, torus_presentation]
	)


func _run_tests() -> void:
	await process_frame
	_assert_boost_dust()

	var skin: Node3D = GliderSkinScene.instantiate()
	root.add_child(skin)

	var boost_node := skin.get_node_or_null(BOOST_VFX_PATH)
	_fail_unless(boost_node != null, "BoostVfx should live under BoostVfxPivot on ThrusterSocket")

	var vfx := boost_node as GliderBoostVfxScript
	_fail_unless(vfx != null, "BoostVfx should use GliderBoostVfx script")

	await process_frame
	await process_frame

	_fail_unless(
		vfx.get_start_mesh_count() == GliderBoostVfxScript.START_COUNT,
		"Expected %d start meshes, got %d"
		% [GliderBoostVfxScript.START_COUNT, vfx.get_start_mesh_count()]
	)
	_fail_unless(
		vfx.get_loop_mesh_count() == GliderBoostVfxScript.LOOP_COUNT,
		"Expected %d loop meshes, got %d"
		% [GliderBoostVfxScript.LOOP_COUNT, vfx.get_loop_mesh_count()]
	)
	_fail_unless(
		vfx.get_end_mesh_count() == GliderBoostVfxScript.END_COUNT,
		"Expected %d end meshes, got %d"
		% [GliderBoostVfxScript.END_COUNT, vfx.get_end_mesh_count()]
	)

	var mesh := vfx.get_target_mesh()
	_fail_unless(mesh != null, "Boost VFX should resolve the flame mesh")

	var orb := vfx.get_orb_mesh()
	_fail_unless(orb != null, "Boost VFX should resolve the shared thruster orb")
	var thruster_orb := skin.get_node_or_null(THRUSTER_ORB_PATH) as MeshInstance3D
	_fail_unless(
		orb == thruster_orb,
		"Boost VFX should borrow ThrusterVfx OrbMesh2"
	)
	var thruster_vfx := skin.get_node_or_null(THRUSTER_VFX_PATH) as GliderThrusterVfxScript
	_fail_unless(thruster_vfx != null, "ThrusterVfx should exist beside BoostVfx")

	await process_frame
	_assert_idle_orb(thruster_vfx, orb)
	_assert_torus_matches_orb(thruster_vfx, orb)
	_fail_unless(not mesh.visible, "Flame should hide while idle")

	_fail_unless(vfx.get_phase() == PHASE_OFF, "Boost VFX should start OFF")
	_assert_boost_lights_hidden(vfx)
	_fail_unless(
		not thruster_vfx.get_omni_light().visible,
		"Thruster omni should stay off while boost is idle"
	)

	_assert_flame_transitions(vfx)
	vfx.debug_simulate_boost_only()
	await process_frame
	_fail_unless(
		vfx.get_phase() == PHASE_START,
		"Shift-only boost should enter START without forward held"
	)
	_fail_unless(mesh.visible, "Flame should show for Shift-only boost")
	_fail_unless(orb.visible, "Shared orb should show for Shift-only boost")
	await _await_fade_in(vfx)
	vfx.debug_simulate_boost_release()
	await process_frame
	for i in 120:
		await process_frame
		if vfx.get_phase() == PHASE_OFF:
			break
	await _await_fade_out(vfx)

	vfx.debug_simulate_boost_press()
	await process_frame
	_fail_unless(vfx.get_phase() == PHASE_START, "Boost press should enter START phase")
	_fail_unless(
		thruster_vfx != null,
		"ThrusterVfx should exist beside BoostVfx"
	)
	_fail_unless(
		not thruster_vfx.is_active(),
		"Thruster should stay inactive during boost START"
	)
	_fail_unless(
		vfx.get_presentation() < 1.0,
		"First frame after boost press should not snap to full presentation"
	)
	_fail_unless(mesh.visible, "Flame should be visible during START fade-in")
	_fail_unless(orb.visible, "Shared orb should stay visible during boost START")

	await _await_fade_in(vfx)
	_assert_orb_tracks_boost(vfx, thruster_vfx, "After START fade-in")
	_assert_boost_lights_active(vfx, thruster_vfx)
	_assert_torus_matches_orb(thruster_vfx, orb)

	var material := vfx.get_material_override()
	_fail_unless(material != null, "Boost VFX should assign material_override")
	var drive: Vector4 = material.get_shader_parameter(&"drive")
	_fail_unless(is_equal_approx(drive.z, vfx.get_presentation()), "Boost flame should track the fade")

	var first_texture := material.get_shader_parameter(&"boost_frame") as Texture2D
	_fail_unless(first_texture != null, "Boost VFX should assign an initial texture")

	var saw_texture_change := false
	for i in 30:
		await process_frame
		var current_material := vfx.get_material_override()
		if current_material != null and current_material.get_shader_parameter(&"boost_frame") != first_texture:
			saw_texture_change = true
			break

	_fail_unless(saw_texture_change, "START sequence should advance texture frames")

	for i in 120:
		await process_frame
		if vfx.get_phase() == PHASE_LOOP:
			break

	_fail_unless(vfx.get_phase() == PHASE_LOOP, "Held boost should enter LOOP after START")
	_assert_orb_tracks_boost(vfx, thruster_vfx, "During LOOP")

	drive = material.get_shader_parameter(&"drive")
	_fail_unless(drive.x == 1.0 and drive.y == 0.0, "Held boost should be fully extended without an ignition pulse")
	var loop_texture := material.get_shader_parameter(&"boost_frame") as Texture2D
	for i in 120:
		await process_frame
		var current_material := vfx.get_material_override()
		if current_material != null and current_material.get_shader_parameter(&"boost_frame") != loop_texture:
			break

	_fail_unless(
		material.get_shader_parameter(&"boost_frame") != loop_texture,
		"LOOP sequence should keep advancing textures"
	)
	if DisplayServer.get_name() != "headless":
		await _assert_flame_views(mesh, orb.get_node("NozzleHeat"))

	vfx.debug_simulate_boost_release()
	await process_frame
	_fail_unless(vfx.get_phase() == PHASE_END, "Boost release should enter END phase")

	for i in 120:
		await process_frame
		if vfx.get_phase() == PHASE_OFF:
			break

	_fail_unless(vfx.get_phase() == PHASE_OFF, "END sequence should return to OFF")
	await _await_fade_out(vfx)
	_assert_boost_lights_hidden(vfx)
	_fail_unless(not mesh.visible, "Flame should hide when OFF")
	await process_frame
	_assert_idle_orb(thruster_vfx, orb)

	vfx.debug_simulate_boost_press()
	await process_frame
	await _await_fade_in(vfx)
	_fail_unless(
		vfx.get_phase() == PHASE_START or vfx.get_phase() == PHASE_LOOP,
		"Boost should be active before forward-release test"
	)
	vfx.debug_simulate_forward_release()
	await process_frame
	_fail_unless(
		vfx.get_phase() != PHASE_OFF,
		"Forward release should not stop boost VFX while Shift is held"
	)
	_fail_unless(mesh.visible, "Flame should stay visible after forward release while boosting")
	_fail_unless(orb.visible, "Orb should stay visible after forward release while boosting")
	vfx.debug_simulate_boost_release()
	await process_frame
	for i in 120:
		await process_frame
		if vfx.get_phase() == PHASE_OFF:
			break
	await _await_fade_out(vfx)
	await process_frame
	_assert_idle_orb(thruster_vfx, orb)

	skin.queue_free()
	print("Glider boost VFX verification passed.")
	quit(0)
