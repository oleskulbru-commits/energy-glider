extends SceneTree

## Render the mountain materials against a normally fogged reference.
## Use the game renderer. Headless Godot cannot read back spatial shaders.
const PEAKS := [
	preload("res://shaders/test/fractured_horizon.gdshader"),
	preload("res://shaders/test/fractured_combat_horizon.gdshader"),
	preload("res://shaders/test/canyons.gdshader"),
]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		print("Mountain fog check requires a renderer")
		quit()
		return
	var view := SubViewport.new()
	view.size = Vector2i(256, 64)
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	camera.set_orthogonal(16.0, 0.1, 3000.0)
	view.add_child(camera)
	var env := Environment.new()
	camera.environment = env
	# No light reaches the rock, so every visible colour must come from fog.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.fog_enabled = true
	env.fog_sky_affect = 0.0
	var materials: Array[ShaderMaterial] = []
	for i in PEAKS.size() + 1:
		var panel := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2(15, 15)
		# The old fog override was strongest at high local rock elevations.
		quad.center_offset = Vector3.UP * 260.0
		panel.mesh = quad
		panel.position.x = 16.0 * (i - 1.5)
		if i > 0:
			var stone := ShaderMaterial.new()
			stone.shader = PEAKS[i - 1]
			materials.append(stone)
			if stone.shader == preload("res://shaders/test/canyons.gdshader"):
				stone.set_shader_parameter(&"distant_headlands", true)
			panel.material_override = stone
		view.add_child(panel)

	var failed := false
	for night in [false, true]:
		env.fog_density = 0.0022 if night else 0.00102
		env.fog_light_color = Color("202644") if night else Color("bd846b")
		var sky := Color("d9af8b")
		for stone in materials:
			stone.set_shader_parameter(&"mountain_fog", Color(env.fog_light_color, env.fog_density))
			stone.set_shader_parameter(&"horizon_color", sky)
		var previous := 0.0
		for depth in [400, 800, 1500, 2400]:
			if night and depth == 2400:
				continue
			camera.position = Vector3(0, 260, depth)
			await RenderingServer.frame_post_draw
			var frame := view.get_texture().get_image()
			var reference := frame.get_pixel(32, 32)
			if reference.b <= previous:
				push_error("Scene fog did not increase at %d m" % depth)
				failed = true
			previous = reference.b
			# At the outer limit all three must have reached the sky tint.
			if depth == 2400:
				reference = sky
			for i in PEAKS.size():
				var sample := frame.get_pixel(96 + 64 * i, 32)
				var error := sample - reference
				if maxf(absf(error.r), maxf(absf(error.g), absf(error.b))) > 3.0 / 255.0:
					push_error("%s at %d m rendered %s, expected %s" % [PEAKS[i].resource_path, depth, sample, reference])
					failed = true
	# Point the setting sun straight through a solid canyon face. The
	# foreground rock must still match scene fog, even on the sun axis.
	var canyon := materials.back() as ShaderMaterial
	camera.position = Vector3(0, 260, 1500)
	env.fog_density = 0.00102
	env.fog_light_color = Color("bd846b")
	canyon.set_shader_parameter(&"mountain_fog", Color(env.fog_light_color, env.fog_density))
	canyon.set_shader_parameter(&"dust_sun", Vector4(0, 0, -1, 1))
	for terraform in [true, false]:
		canyon.set_shader_parameter(&"terraform", terraform)
		await RenderingServer.frame_post_draw
		var image := view.get_texture().get_image()
		var delta := image.get_pixel(224, 32) - image.get_pixel(32, 32)
		if maxf(absf(delta.r), maxf(absf(delta.g), absf(delta.b))) > 3.0 / 255.0:
			push_error("Low sun leaked through the canyon (terraform %s): %s" % [terraform, delta])
			failed = true
	view.free()
	print("Mountain fog ", "failed" if failed else "passed")
	quit(1 if failed else 0)
