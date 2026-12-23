extends SceneTree

const DayNightCycleScript = preload("res://scripts/world/day_night_cycle.gd")
const NightSurvivalScript = preload("res://scripts/world/night_survival.gd")
const ExpeditionStateScript = preload("res://scripts/game/expedition_state.gd")

var _failed := false


func _init() -> void:
	call_deferred("_run_tests")


func _fail_unless(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failed = true


func _run_tests() -> void:
	_verify_phase_lengths()
	_verify_night_gate()
	_verify_kill_threshold()
	_verify_sun_arc()
	_verify_desert_heat()
	_verify_sky_cycle()
	if _failed:
		quit(1)
		return
	print("Night survival verification passed.")
	quit(0)


func _verify_phase_lengths() -> void:
	_fail_unless(
		is_equal_approx(DayNightCycleScript.night_starts_at_fraction(180.0, 180.0), 0.5),
		"Equal day/night phases should split the cycle at 0.5"
	)
	_fail_unless(
		is_equal_approx(DayNightCycleScript.night_starts_at_fraction(180.0, 180.0) * 360.0, 180.0),
		"Night should begin after 180 seconds when both phases are 180"
	)


func _verify_night_gate() -> void:
	_fail_unless(
		NightSurvivalScript.NIGHT_WARNING_TEXT
		== "Night has arrived. Get to an upgrade tower or face the darkness.",
		"Night warning copy mismatch"
	)
	_fail_unless(
		is_equal_approx(NightSurvivalScript.UNPROTECTED_KILL_SEC, 30.0),
		"Unprotected night kill should be 30 seconds"
	)


func _verify_kill_threshold() -> void:
	_fail_unless(
		not NightSurvivalScript.should_kill_unprotected(29.9),
		"Should not kill before 30 unprotected seconds"
	)
	_fail_unless(
		NightSurvivalScript.should_kill_unprotected(30.0),
		"Should kill at 30 unprotected seconds"
	)
	_fail_unless(
		NightSurvivalScript.should_kill_unprotected(45.0),
		"Should kill after 30 unprotected seconds"
	)


func _verify_sun_arc() -> void:
	var day_phase := 240.0
	var night_phase := 240.0
	var day_fraction := DayNightCycleScript.night_starts_at_fraction(day_phase, night_phase)
	var max_elev := 32.0
	var boot_t := 20.0 / (day_phase + night_phase)

	var boot_pos := DayNightCycleScript.sun_position_for_time(boot_t, day_fraction, max_elev)
	_fail_unless(boot_pos.y > 0.0, "Boot sun should be above the horizon (got y=%.3f)" % boot_pos.y)

	var noon_pos := DayNightCycleScript.sun_position_for_time(day_fraction * 0.5, day_fraction, max_elev)
	_fail_unless(
		absf(rad_to_deg(asin(clampf(noon_pos.y, -1.0, 1.0))) - max_elev) < 0.5,
		"Noon sun elevation should match max (got %.1f deg)" % rad_to_deg(asin(noon_pos.y))
	)
	_fail_unless(noon_pos.z > 0.5, "Noon sun should be in the southern sky (+Z)")

	var dawn_pos := DayNightCycleScript.sun_position_for_time(0.0, day_fraction, max_elev)
	_fail_unless(dawn_pos.x > 0.5, "Dawn sun should rise in the east (+X)")

	var dusk_pos := DayNightCycleScript.sun_position_for_time(
		day_fraction - 0.001,
		day_fraction,
		max_elev
	)
	_fail_unless(dusk_pos.x < -0.5, "Dusk sun should set in the west (-X)")
	var after_dusk := DayNightCycleScript.sun_position_for_time(day_fraction + 0.001, day_fraction, max_elev)
	var before_dawn := DayNightCycleScript.sun_position_for_time(0.999, day_fraction, max_elev)
	_fail_unless(after_dusk.y < 0.0 and after_dusk.distance_to(dusk_pos) < 0.02, "Sun jumped at sunset")
	_fail_unless(before_dawn.y < 0.0 and before_dawn.distance_to(dawn_pos) < 0.02, "Sun jumped at sunrise")


func _verify_desert_heat() -> void:
	var cycle := DayNightCycleScript.new()
	var day := cycle.get_day_fraction()
	var dawn := DayNightCycleScript.DesertHeat.intensity(0.0, cycle.get_heat_factor(), 0.0)
	cycle.time_normalized = day * 0.5
	var noon := DayNightCycleScript.DesertHeat.intensity(0.5, cycle.get_heat_factor(), 0.0)
	var shadow := DayNightCycleScript.DesertHeat.intensity(0.5, cycle.get_heat_factor(), 1.0)
	cycle.time_normalized = day * 0.95
	var sunset := DayNightCycleScript.DesertHeat.intensity(0.95, cycle.get_heat_factor(), 0.0)
	cycle.time_normalized = day
	var night := DayNightCycleScript.DesertHeat.intensity(1.0, cycle.get_heat_factor(), 0.0)
	_fail_unless(dawn > 0.0 and dawn < sunset and sunset < noon and is_equal_approx(noon, 1.0),
			"Heat should peak at noon and linger over the title's sunset")
	_fail_unless(night == 0.0 and shadow == 0.0, "Both dusk and local night should clear heat distortion")
	cycle.free()


func _verify_sky_cycle() -> void:
	var cycle := DayNightCycleScript.new()
	var world := WorldEnvironment.new()
	world.environment = load("res://assets/environment/game_world_env.tres")
	var sun := DirectionalLight3D.new()
	var camera := Camera3D.new()
	cycle.add_child(world)
	cycle.add_child(sun)
	cycle.add_child(camera)
	cycle.world_environment_path = cycle.get_path_to(world)
	cycle.sun_path = cycle.get_path_to(sun)
	# Unequal durations catch accidental assumptions about a 50/50 split.
	cycle.day_phase_sec = 300.0
	cycle.night_phase_sec = 150.0
	root.add_child(cycle)
	camera.make_current()
	var sky := world.environment.sky.sky_material as ShaderMaterial
	_fail_unless(sky != null and sky.shader != null, "Game environment should bind the desert sky")
	if sky == null:
		cycle.free()
		return
	var boot: Color = sky.get_shader_parameter("horizon_color")
	var day := cycle.get_day_fraction()
	var night := 1.0 - day
	for fraction in [0.14, 0.91]:
		cycle.time_normalized = day * fraction
		cycle._apply_time_visuals()
		_fail_unless(sun.light_color.r > sun.light_color.b + 0.3, "Golden hour should warm the dunes")
		var direction: Vector3 = sky.get_shader_parameter("sun_direction")
		_fail_unless(direction.is_equal_approx(sun.basis.z), "Sun disc should follow the directional light")

	cycle.time_normalized = 0.0
	cycle._apply_time_visuals()
	var dawn: Color = sky.get_shader_parameter("horizon_color")
	cycle.time_normalized = day
	cycle._apply_time_visuals()
	var dusk: Color = sky.get_shader_parameter("horizon_color")
	_fail_unless(dusk.g < dawn.g and dusk.b < dawn.b, "Sunset should be redder than sunrise")

	var twilight := DayNightCycleScript.TWILIGHT_FRACTION * 0.5
	var transmission := exp(-NightVolume.DENSITY * NightVolume.RADIUS_M)
	for fraction in [twilight, 1.0 - twilight]:
		cycle.time_normalized = day + fraction * night
		cycle._apply_time_visuals()
		var blue: Color = sky.get_shader_parameter("horizon_color")
		_fail_unless(cycle.is_night() and blue.b > blue.r and blue.b > 0.65, "Blue hour should be cool and luminous")
		_fail_unless(is_equal_approx(sky.get_shader_parameter("local_night"), 0.5), "Twilight should fade gradually")
		var gain: float = sky.get_shader_parameter("star_gain")
		_fail_unless(is_equal_approx(gain * lerpf(1.0, transmission, 0.5), 1.0),
			"Twilight haze should preserve the stars' natural fade")

	_fail_unless(get_nodes_in_group("night_volume").is_empty(), "Clock haze must not create a boss volume")
	var volume := NightVolume.new()
	cycle.add_child(volume)
	volume.mark_formed()
	cycle.time_normalized = day * 0.5
	cycle._apply_time_visuals()
	var midnight: Color = sky.get_shader_parameter("horizon_color")
	var fog_density := world.environment.fog_density
	var boss_material := volume.get_node("Mesh").material_override as ShaderMaterial
	_fail_unless(not cycle.is_night(), "Local night should not change the clock")
	_fail_unless(is_equal_approx(sky.get_shader_parameter("star_gain"), 1.0), "Boss-only night should keep its original stars")
	_fail_unless(midnight.is_equal_approx(DayNightCycleScript.MIDNIGHT[DayNightCycleScript.HORIZON]), "Night volume should darken the daytime sky")
	var haze := cycle._night_haze
	_fail_unless(haze != null and not haze.visible, "Daylight should clear the clock haze")
	if haze == null:
		cycle.free()
		return

	var material := haze.material_override as ShaderMaterial
	for fraction in [0.1, 0.5, 0.9]:
		camera.position += Vector3(140.0, 12.0, -8.0)
		cycle.time_normalized = day + fraction * night
		cycle._apply_time_visuals()
		_fail_unless(haze.visible and haze.global_position.is_equal_approx(camera.global_position),
			"Clock haze should stay centered on a moving camera")
		_fail_unless(midnight.is_equal_approx(sky.get_shader_parameter("horizon_color"))
			and is_equal_approx(fog_density, world.environment.fog_density), "Clock night should match the boss sky and fog")
		_fail_unless(sun.basis.z.y > 0.4, "Night fill should stay above the dune crests")
		_fail_unless(is_equal_approx(sky.get_shader_parameter("star_gain") * transmission, 1.0),
			"Clock haze should preserve the original starlight")
		for key in ["radius_m", "density", "night_color", "edge_fade_m", "alpha_mul"]:
			_fail_unless(material.get_shader_parameter(key) == boss_material.get_shader_parameter(key),
				"Clock haze should match the boss's %s" % key)

	volume.global_position = camera.global_position
	cycle._apply_time_visuals()
	_fail_unless(not haze.visible, "Clock haze should not stack with the Sun Eater")
	volume.set_visuals_enabled(false)
	cycle.time_normalized = day
	cycle._apply_time_visuals()
	_fail_unless(haze.visible and midnight.is_equal_approx(sky.get_shader_parameter("horizon_color")),
		"Hiding the boss sphere at dusk should keep the camera inside it dark")
	volume.free()
	cycle.skip_to_dawn()
	_fail_unless(not haze.visible, "Tower wait should clear the haze immediately")
	_fail_unless(is_equal_approx(sky.get_shader_parameter("star_gain"), 1.0), "Dawn should reset star brightness")
	_fail_unless(boot.is_equal_approx(sky.get_shader_parameter("horizon_color")), "Tower wait should restore morning light")
	cycle.free()
