extends SceneTree

## Run with a graphics driver to also verify the composited light from real materials.
const Gain := preload("res://scripts/vfx/vfx_intensity.gd")
const SKIN := preload("res://scenes/player/the_glider_skin.tscn")
const CONTACT := preload("res://scripts/vfx/laser_contact.gd")
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)


func _run() -> void:
	var shader := FileAccess.get_file_as_string("res://shaders/vfx_intensity.gdshaderinc")
	var gains := (Gain as Script).get_script_constant_map()
	var previous := 0.0
	for role in ["RESIDUAL", "TRAIL", "DISCHARGE", "IMPACT", "PEAK"]:
		var gain: float = gains[role]
		_check(shader.contains("VFX_%s = %.2f;" % [role, gain]), role + " differs on the GPU")
		_check(gain > previous, role + " should be stronger than the preceding tier")
		previous = gain
	_check(is_equal_approx(Gain.PEAK, 1.0), "Peaks should keep their original exposure")
	_check_exhaust()
	var goo := CrawlerGoo.new()
	root.add_child(goo)
	_check(is_equal_approx(goo._mark.albedo_mix, Gain.RESIDUAL), "Stains should recede behind fresh hits")
	goo.free()
	var host := Node3D.new()
	var loop := DroneDamageSparkVfx.build_looping_sparks(host, Color.WHITE)
	var ember := (loop.draw_pass_1 as QuadMesh).material as ShaderMaterial
	var hit := SparkParticleVfx.tinted_material(Color.WHITE)
	_check(ember.get_shader_parameter(&"lingering") == true, "Looping sparks need the residual tier")
	_check(hit.get_shader_parameter(&"lingering") != true, "Looping sparks changed the shared burst")
	host.free()
	if DisplayServer.get_name() != "headless":
		await _check_rendered_light(ember, hit)
		await _check_tracer_fog()
	if not _failed:
		print("VFX intensity verification passed.")
	quit(int(_failed))


func _check_exhaust() -> void:
	var skin := SKIN.instantiate()
	var hover := skin.find_child("HoverThrusterVfx", true, false) as GliderHoverThrusterVfx
	var cruise := skin.find_child("ThrusterVfx", true, false) as GliderThrusterVfx
	var boost := skin.find_child("BoostVfx", true, false) as GliderBoostVfx
	var source_alpha := hover.shading_material.albedo_color.a
	root.add_child(skin)
	_check(is_equal_approx(hover._scene_material.albedo_color.a, source_alpha * Gain.RESIDUAL),
		"Hover should have the quietest exhaust")
	_check(is_equal_approx(hover.shading_material.albedo_color.a, source_alpha),
		"Hover changed the shared material")
	_check(is_equal_approx(cruise.get_cylinder_base_albedo_alpha(), Gain.TRAIL),
		"Cruise should leave room for boost")
	boost.debug_simulate_boost_only()
	boost._process(boost.fade_in_duration)
	var drive: Vector4 = boost.get_material_override().get_shader_parameter(&"drive")
	_check(is_equal_approx(drive.z, Gain.BOOST_EXHAUST), "Boost should reach its calibrated peak")
	boost.set_boost_intensity(0.5)
	drive = boost.get_material_override().get_shader_parameter(&"drive")
	_check(is_equal_approx(drive.z, Gain.BOOST_EXHAUST * 0.5), "Boost intensity should apply once")
	skin.free()


func _check_rendered_light(ember: ShaderMaterial, hit: ShaderMaterial) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(65, 65)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1.0
	camera.position.z = 5.0
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color.BLACK
	viewport.add_child(camera)

	# A flat mask isolates additive gain from the spark art and particle counts.
	var white := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	white.fill(Color.WHITE)
	var mask := ImageTexture.create_from_image(white)
	var quad := MeshInstance3D.new()
	quad.mesh = QuadMesh.new()
	viewport.add_child(quad)
	for material: ShaderMaterial in [ember, hit]:
		material.set_shader_parameter(&"Base_Texture", mask)
		material.set_shader_parameter(&"Streak_Mask", mask)
		material.set_shader_parameter(&"GlowStrength", 0.25)
		quad.material_override = material
		var gain := Gain.RESIDUAL if material == ember else Gain.IMPACT
		var light := await _sample(viewport)
		_check(absf(light - 0.25 * gain) < 0.012, "Unexpected spark exposure at gain %s" % gain)
	quad.free()

	# Use a low-power contact to measure the core below display saturation.
	var contact := CONTACT.new()
	viewport.add_child(contact)
	contact.show()
	contact.set_instance_shader_parameter(&"power", 0.035)
	# An idle contact must survive a full tick before the first damage pulse.
	await RenderingServer.frame_post_draw
	var steady := await _sample(viewport)
	contact.flash(0.12)
	contact.set_process(false)
	var pulse := await _sample(viewport)
	contact.flash(0.17, true)
	contact.set_process(false)
	var critical := await _sample(viewport)
	print("Mean linear RGB at laser contact, steady / hit / critical = %.3f / %.3f / %.3f" % [
		steady, pulse, critical])
	_check(steady > 0.0 and steady < pulse and pulse < critical,
		"Laser contact should distinguish continuous fire, damage and critical pulses")
	contact._process(0.17)
	var settled := await _sample(viewport)
	_check(absf(steady - settled) < 0.005, "Laser contact stayed bright after a critical hit")
	viewport.queue_free()


func _sample(viewport: SubViewport) -> float:
	await RenderingServer.frame_post_draw
	var color := viewport.get_texture().get_image().get_pixel(32, 32).srgb_to_linear()
	return (color.r + color.g + color.b) / 3.0


func _check_tracer_fog() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(321, 161)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.fov = 53.130102 # The visible height equals the distance to the camera.
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	env.fog_light_color = Color.WHITE
	env.fog_density = 0.006
	camera.environment = env
	viewport.add_child(camera)

	# Draw the actual bullet mesh without running its movement or collision logic.
	var bullet := preload("res://scenes/weapons/rifle_bullet.tscn").instantiate()
	var tracer := MeshInstance3D.new()
	tracer.mesh = (bullet.get_node("Visual") as MeshInstance3D).mesh
	bullet.free()
	tracer.position = Vector3(0, 2.5, -10)
	viewport.add_child(tracer)
	tracer.set_instance_shader_parameter(&"tail_world", Vector3(-1.6, 2.5, -10))
	var optics := preload("res://scripts/vfx/drone_laser_optics.gd").new()
	viewport.add_child(optics)
	optics.set_process(false)
	optics._build_visuals()
	optics._lens.hide()
	optics.position = Vector3(-6, -2.5, -10)
	optics._aim_point = Vector3(6, -2.5, -10)
	optics._beam(0.30, 0.0)
	await RenderingServer.frame_post_draw
	var frame := viewport.get_texture().get_image()
	var background := frame.get_pixel(16, 80)
	_check(background.r < 0.05, "The fog test needs a dark background to reveal stray light")
	# Sample inside each quad, away from its luminous center line.
	_check(frame.get_pixel(159, 40).r > 0.6, "The rifle glint disappeared in fog")
	_check(frame.get_pixel(146, 47) == background, "Fog revealed the tracer rectangle")
	_check(frame.get_pixel(160, 120).r > 0.5, "The aiming laser needs a core without blowing sand")
	_check(frame.get_pixel(160, 127) == background, "Fog revealed the sight rectangle")

	env.background_color = Color.WHITE
	optics.position = Vector3(-60, 0, -120)
	optics._aim_point = Vector3(60, 0, -120)
	optics._beam(0.30, 0.0)
	# Let the new background reach the render thread before reading it back.
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	frame = viewport.get_texture().get_image()
	_check(frame.get_pixel(16, 80).g > 0.9, "The sky test needs a bright background")
	var core := frame.get_pixel(160, 80)
	_check(core.r > core.g + 0.3, "The distant aiming laser washed out against bright sky")
	viewport.queue_free()
