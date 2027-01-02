extends SceneTree

const GliderHeadlightsScript = preload("res://scripts/player/glider_headlights.gd")
const GliderPlayerScript = preload("res://scripts/player/glider_player.gd")
const DayNightCycleScript = preload("res://scripts/world/day_night_cycle.gd")
const GliderSkinScene = preload("res://scenes/player/the_glider_skin.tscn")
const GliderScene = preload("res://scenes/player/glider.tscn")
const NIGHT_ENERGY := 60.0
const NIGHT_RANGE_M := 200.0

const HEADLIGHTS_PATH := "Model/GliderRoot/GliderBoard/Glider_Headlights"
const SPOTLIGHT_PATH := "Model/GliderRoot/GliderBoard/Glider_Headlights/SpotLight3D"
const GLIDER_SPOTLIGHT_PATH := (
	"Visual/GliderSkin/Model/GliderRoot/GliderBoard/Glider_Headlights/SpotLight3D"
)


func _fail_unless(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		quit(1)


func _init() -> void:
	call_deferred("_run_tests")


func _spawn_day_night() -> DayNightCycle:
	var cycle: DayNightCycle = DayNightCycleScript.new()
	cycle.name = "VerifyDayNight"
	cycle.day_phase_sec = 180.0
	cycle.night_phase_sec = 180.0
	root.add_child(cycle)
	return cycle


func _find_headlight_mesh(headlights_node: Node) -> MeshInstance3D:
	for child in headlights_node.get_children():
		if child is MeshInstance3D:
			return child as MeshInstance3D
		var nested := _find_headlight_mesh(child)
		if nested != null:
			return nested
	return null


func _surface_index_by_name(mesh: MeshInstance3D, surface_name: String) -> int:
	if mesh.mesh == null:
		return -1
	var array_mesh := mesh.mesh as ArrayMesh
	if array_mesh == null:
		return -1
	for surface_index in array_mesh.get_surface_count():
		if array_mesh.surface_get_name(surface_index) == surface_name:
			return surface_index
	return -1


func _surface_material(mesh: MeshInstance3D, surface_index: int) -> StandardMaterial3D:
	var override := mesh.get_surface_override_material(surface_index)
	if override is StandardMaterial3D:
		return override as StandardMaterial3D
	if mesh.mesh == null:
		return null
	var source := mesh.mesh.surface_get_material(surface_index)
	if source is StandardMaterial3D:
		return source as StandardMaterial3D
	return null


func _assert_surface_emission(
	headlights_node: Node,
	night_blend: float,
	lens_should_emit: bool
) -> void:
	var headlight_mesh := _find_headlight_mesh(headlights_node)
	_fail_unless(headlight_mesh != null, "Glider_Headlights should include a MeshInstance3D")

	var lens_index := _surface_index_by_name(headlight_mesh, "Headlights")
	if lens_index < 0:
		lens_index = 1
	var housing_index := _surface_index_by_name(headlight_mesh, "Glider_mat")
	if housing_index < 0:
		housing_index = 0

	var lens_material := _surface_material(headlight_mesh, lens_index)
	_fail_unless(lens_material != null, "Headlights surface should have a StandardMaterial3D")
	_fail_unless(
		lens_material.emission_enabled == lens_should_emit,
		"Headlights surface emission_enabled should be %s at night blend %.3f"
		% [lens_should_emit, night_blend]
	)
	if lens_should_emit:
		_fail_unless(lens_material.emission.is_equal_approx(Color("209cff")),
			"The lens should glow the same cyan as the beam core")
		_fail_unless(
			lens_material.emission_energy_multiplier >= 3.0 * night_blend - 0.05,
			"Headlights surface should glow at night (energy %.3f, night %.3f)"
			% [lens_material.emission_energy_multiplier, night_blend]
		)

	var housing_material := _surface_material(headlight_mesh, housing_index)
	_fail_unless(housing_material != null, "Glider_mat surface should have a StandardMaterial3D")
	_fail_unless(
		not housing_material.emission_enabled,
		"Glider_mat housing should not emit (emission_enabled=%s, energy %.3f)"
		% [housing_material.emission_enabled, housing_material.emission_energy_multiplier]
	)
	_fail_unless(
		headlight_mesh.get_surface_override_material(housing_index) == null,
		"Housing surface should not receive a runtime emission override"
	)


## Project a ray from the lamp onto its mask. The glider faces +Z, so right is -X.
func _beam_at(spot: SpotLight3D, mask: Image, right: float, down: float) -> Color:
	var ray := spot.global_basis.orthonormalized().inverse() * Vector3(-right, -down, 1.0)
	if ray.z >= 0.0:
		return Color.BLACK
	var width := -2.0 * ray.z * tan(deg_to_rad(spot.spot_angle))
	var uv := Vector2(0.5, 0.5) + Vector2(ray.x, -ray.y) / width
	if not Rect2(0, 0, 1, 1).has_point(uv):
		return Color.BLACK
	return mask.get_pixelv(Vector2i(uv * Vector2(mask.get_size()))).srgb_to_linear()


func _verify_high_beam(spot: SpotLight3D) -> void:
	_fail_unless(spot.shadow_enabled, "Forward+ needs the shadow matrix to project the beam")
	_fail_unless(spot.light_projector != null, "Missing high-beam projector")
	if spot.light_projector == null:
		return
	var mask := spot.light_projector.get_image()
	_fail_unless(spot.light_color.is_equal_approx(Color.WHITE), "The projector supplies the beam colors")
	# Both tints have full blue, so this channel retains the original intensity profile.
	for side in [-1.0, 1.0]:
		var core := _beam_at(spot, mask, side * 0.17, 0.08)
		var fringe := _beam_at(spot, mask, side * 0.65, 0.12)
		_fail_unless(core.b > 0.7 and core.g > core.b * 0.3 and core.r < core.b * 0.03,
			"Missing cyan reflector hotspot")
		_fail_unless(fringe.b > 0.12 and fringe.g < fringe.b * 0.15 and fringe.r > fringe.b * 0.02,
			"Missing violet shoulder light")
		_fail_unless(_beam_at(spot, mask, side * 0.17, 0.0).b > 0.8,
			"Both reflectors should reach the horizon")
	_fail_unless(_beam_at(spot, mask, 0.0, -0.10).b > 0.5,
		"High beam should light obstacles and rising ground above the horizon")
	_fail_unless(_beam_at(spot, mask, 0.0, -0.32).b < 0.03,
		"High beam should taper off above the road")
	# The test skin is at the origin. Sample flat ground at normal hover height.
	var lamp_height := GliderPhysics.BASE_HEIGHT + spot.global_position.y
	_fail_unless(_beam_at(spot, mask, 0.0, lamp_height / (NIGHT_RANGE_M * 0.9)).b > 0.9,
		"The center of the beam should cover flat ground near maximum range")
	_fail_unless(_beam_at(spot, mask, 0.0, 0.55).b < 0.05, "Near-field wash should fade out")


func _verify_banked_turns(glider: GliderPlayerScript, spot: SpotLight3D) -> void:
	glider.set_physics_process(false)
	var visual := glider.get_node("Visual") as Node3D
	var mount := spot.position
	var level_beam := spot.global_basis.orthonormalized()
	for up in [Vector3.UP, Vector3(0.28, 1.0, -0.18).normalized()]:
		glider._ground_normal = up
		glider._predictive_pitch_normal = up
		for bank in [-GliderPlayerScript.BANK_ANGLE, GliderPlayerScript.BANK_ANGLE, 0.0]:
			glider._yaw = deg_to_rad(bank + 55.0)
			glider.rotation.y = glider._yaw
			var deck := glider._build_deck_world_basis(up, 0.0)
			visual.global_basis = glider._build_deck_world_basis(up, deg_to_rad(bank))
			await process_frame
			_fail_unless(spot.position.is_equal_approx(mount), "The light should stay on the nose")
			# Allow slight idle movement of the animated board.
			var expected := (deck * level_beam).get_rotation_quaternion()
			var actual := spot.global_basis.get_rotation_quaternion()
			_fail_unless(actual.angle_to(expected) < deg_to_rad(0.5),
				"High beam should follow heading and slope without banking (bank %s, up %s)" % [bank, up])


func _run_tests() -> void:
	await process_frame

	var cycle := _spawn_day_night()
	cycle.set_process(false)

	var skin: Node3D = GliderSkinScene.instantiate()
	root.add_child(skin)

	var headlights_node := skin.get_node_or_null(HEADLIGHTS_PATH)
	_fail_unless(headlights_node != null, "Glider_Headlights should live under GliderBoard")

	var headlights := headlights_node as GliderHeadlightsScript
	_fail_unless(headlights != null, "Glider_Headlights should use GliderHeadlights script")

	var spot := skin.get_node_or_null(SPOTLIGHT_PATH) as SpotLight3D
	_fail_unless(spot != null, "SpotLight3D should live under Glider_Headlights")
	_verify_high_beam(spot)

	await process_frame
	await process_frame

	cycle.time_normalized = cycle.get_day_fraction() * 0.5
	cycle.call("_apply_time_visuals")
	await process_frame

	var day_night := cycle.get_night_blend()
	_fail_unless(
		not spot.visible,
		"Headlight should be hidden during day (night blend %.3f, energy %.3f)"
		% [day_night, spot.light_energy]
	)
	_fail_unless(
		spot.light_energy < 0.05,
		"Headlight energy should fade out during day (got %.3f)" % spot.light_energy
	)
	_fail_unless(
		headlights.get_emission_energy() < 0.05,
		"Headlight emission should be off during day (got %.3f)"
		% headlights.get_emission_energy()
	)
	_assert_surface_emission(headlights_node, day_night, false)

	cycle.time_normalized = cycle.get_day_fraction() - DayNightCycleScript.TRANSITION_BLEND * 0.5
	cycle.call("_apply_time_visuals")
	await process_frame
	_fail_unless(spot.visible and absf(spot.light_energy - NIGHT_ENERGY * 0.5) < 0.05,
		"The beam should fade in at dusk")

	cycle.time_normalized = cycle.get_day_fraction() + 0.25
	cycle.call("_apply_time_visuals")
	await process_frame

	var night_blend := cycle.get_night_blend()
	_fail_unless(night_blend > 0.9, "Night sample should have high night blend (got %.3f)" % night_blend)
	_fail_unless(spot.visible, "Headlight should be visible at night")
	_fail_unless(
		absf(spot.light_energy - NIGHT_ENERGY * night_blend) < 0.05,
		"Headlight energy should scale with night blend (got %.3f, expected %.3f)"
		% [spot.light_energy, NIGHT_ENERGY * night_blend]
	)
	_fail_unless(
		headlights.get_emission_energy() >= 3.0 * night_blend - 0.05,
		"Headlight emission should reach at least 3 at full night (got %.3f, night %.3f)"
		% [headlights.get_emission_energy(), night_blend]
	)
	_assert_surface_emission(headlights_node, night_blend, true)

	skin.queue_free()

	var glider := GliderScene.instantiate() as GliderPlayerScript
	_fail_unless(glider != null, "Glider scene should root on GliderPlayer")
	glider.get_node("HoverboardAudio").free()
	root.add_child(glider)
	await process_frame
	await process_frame

	var glider_spot := glider.get_node_or_null(GLIDER_SPOTLIGHT_PATH) as SpotLight3D
	_fail_unless(glider_spot != null, "Glider scene should include a headlight spotlight")

	var glider_headlights := glider.get_node_or_null(
		"Visual/GliderSkin/Model/GliderRoot/GliderBoard/Glider_Headlights"
	) as GliderHeadlightsScript
	_fail_unless(glider_headlights != null, "Glider scene should include GliderHeadlights")

	cycle.time_normalized = cycle.get_day_fraction() + 0.25
	cycle.call("_apply_time_visuals")
	await process_frame
	_fail_unless(glider_spot.visible, "Headlight should be visible at night on glider scene")
	_fail_unless(is_equal_approx(glider_spot.spot_range, NIGHT_RANGE_M),
		"Night headlight range should be %.0f m, got %.1f m" % [NIGHT_RANGE_M, glider_spot.spot_range])
	await _verify_banked_turns(glider, glider_spot)

	glider.end_run("verify")
	await process_frame

	_fail_unless(not glider_spot.visible, "Headlight should hide when run has ended")
	_fail_unless(
		glider_spot.light_energy < 0.05,
		"Headlight energy should be zero when run has ended (got %.3f)" % glider_spot.light_energy
	)
	_fail_unless(
		glider_headlights.get_emission_energy() < 0.05,
		"Headlight emission should be off when run has ended (got %.3f)"
		% glider_headlights.get_emission_energy()
	)

	glider.queue_free()
	cycle.queue_free()
	print("Glider headlight verification passed.")
	quit(0)
