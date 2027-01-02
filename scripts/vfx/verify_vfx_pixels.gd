extends SceneTree

## Run with a graphics driver to measure the spacing of rendered texels too.
const BURN := preload("res://assets/vfx/shaders/ground_burn_decal.gdshader")
const VfxPixels := preload("res://scripts/vfx/vfx_pixels.gd")
const PIXELS_PER_METRE := 128
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error(message)


func _run() -> void:
	var sand := preload("res://assets/materials/sand.tres")
	var terrain_density := sand.albedo_texture.get_width() * sand.uv1_scale.x
	_check(is_equal_approx(terrain_density, preload("res://scripts/materials/texel_density.gd").WORLD),
		"Terrain density changed under the projected effects")
	var density := terrain_density * 0.5
	var grid := FileAccess.get_file_as_string("res://shaders/vfx_pixels.gdshaderinc")
	_check(grid.contains("VFX_TEXELS_PER_M = %.1f;" % density), "Ground marks should span two terrain texels")
	_check(VfxPixels.SOFT_TEXELS_PER_M == 24.0 and grid.contains("VFX_SOFT_TEXELS_PER_M = 24.0;"),
		"Cached masks and soft effects should use 24 texels per metre")
	_check(grid.contains("VFX_FINE_TEXELS_PER_M = 48.0;"), "Fine effects should use 48 texels per metre")
	_check(ProjectSettings.get_setting("rendering/textures/decals/filter") == RenderingServer.DECAL_FILTER_NEAREST,
		"Decals should use nearest filtering")
	_check(ProjectSettings.get_setting("rendering/textures/light_projectors/filter") == RenderingServer.LIGHT_PROJECTOR_FILTER_NEAREST,
		"Projected reticles should use nearest filtering")
	for name in [
		"thruster_cylinder", "thruster_cylinder_cruise", "boost_cylinder", "boost_cylinder_scene",
	]:
		var mat := load("res://assets/materials/vfx/%s.tres" % name) as StandardMaterial3D
		_check(mat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST, name + " should use nearest filtering")
	var muzzle := preload("res://assets/materials/vfx/laser_pulse_muzzle.tres")
	_check(muzzle.shader == preload("res://shaders/muzzle_flash.gdshader") and
		muzzle.shader.code.contains("filter_nearest"), "Muzzle flashes should sample nearest")
	for name in ["fire_v1_particle", "fire_v2_particle"]:
		var flame := load("res://assets/materials/vfx/%s.tres" % name) as ShaderMaterial
		var mask := flame.get_shader_parameter(&"fire_tex") as Texture2D
		_check(mask.get_width() >= 48 and flame.shader.code.contains("fire_tex : filter_nearest"),
			name + " needs enough source detail for a two-metre flame")
	_check_effect_shaders()
	var fallback := GliderVfxFlipbook.resolve_material(null, null, 1.0)
	_check(fallback.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST, "Glider flipbook fallback blurs frames")
	_check_glider_frames()
	GroundReticle.warmup()
	_check(is_equal_approx(GroundReticle.RING_PX / GroundReticle.MARKER_RADIUS_M, density),
		"Projected warnings should keep the ground mark grid")
	_check(GroundReticle._frames[0].get_width() == GroundReticle.MASK_SIZE, "Unexpected projector mask resampling")
	if DisplayServer.get_name() != "headless":
		await _check_rendered_spacing(density)
	if _failures == 0:
		print("VFX pixel verification passed.")
	quit(int(_failures > 0))


func _check_effect_shaders() -> void:
	var ground := ["assets/vfx/shaders/laser_impact_shockwave"]
	var soft := [
		"shaders/fire_particle", "shaders/rocket_flash", "shaders/muzzle_flash",
		"shaders/rocket_smoke", "shaders/drone_debris_smoke", "assets/vfx/shaders/aerial_explosion",
		"shaders/rocket_motor", "scenes/enemies/rebel_drones/drone_missile_streak", "shaders/crawler_goo",
	]
	var fine := [
		"assets/vfx/shaders/drone_hit_spark", "shaders/rifle_tracer", "shaders/drone_mg_tracer",
		"assets/vfx/shaders/laser_tracer", "assets/vfx/shaders/laser_beam", "assets/vfx/shaders/laser_contact",
		"shaders/drone_laser_head", "shaders/drone_laser_plasma", "assets/vfx/shaders/leaper_wake",
		"shaders/glider_boost_flame", "shaders/glider_nozzle",
	]
	var mixed := ["shaders/rocket_fragments", "shaders/rifle_flash"]
	for path in ground + soft + fine + mixed:
		var shader := load("res://%s.gdshader" % path) as Shader
		if path in ground:
			_check(shader.code.contains("VFX_TEXELS_PER_M"), path + " needs the ground grid")
		if path in soft or path in mixed:
			_check(shader.code.contains("VFX_SOFT_TEXELS_PER_M"), path + " needs the soft grid")
		if path in fine or path in mixed:
			_check(shader.code.contains("VFX_FINE_TEXELS_PER_M"), path + " needs the fine grid")
		for line in shader.code.split("\n"):
			if line.begins_with("uniform sampler2D"):
				_check(line.contains("filter_nearest"), path + " needs nearest sampling")


func _check_glider_frames() -> void:
	# The bright part of the hover clip is too short for the cruise reduction.
	var skin := preload("res://scenes/player/the_glider_skin.tscn").instantiate()
	root.add_child(skin)
	var hover := skin.find_child("HoverThrusterVfx", true, false) as GliderHoverThrusterVfx
	hover._apply_frame(0)
	var dir := GliderThrusterVfx.CLIP_DIR
	var prefix := GliderThrusterVfx.CLIP_PREFIX
	var source := VfxFlipbook.load_texture_sequence(dir, prefix, GliderThrusterVfx.LOOP_COUNT)
	_check(hover._meshes.size() == 4, "Expected all four underboard jets")
	var frames: Array[Texture2D] = []
	for mesh in hover._meshes:
		var mat := mesh.material_override as StandardMaterial3D
		_check(mat.albedo_texture in source and mat.emission_texture == mat.albedo_texture,
			"Hover jets should reuse full-resolution frames")
		_check(mat.albedo_texture not in frames, "Hover jet animation phases should be staggered")
		frames.append(mat.albedo_texture)
		_check(mat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST, "Hover jets should sample nearest")
	skin.free()
	var jet := GliderVfxFlipbook.load_texture_sequence(dir, prefix, 1, Vector2(PI * 0.1495, 1.997))
	var boost := GliderVfxFlipbook.load_texture_sequence(
		GliderBoostVfx.START_CLIP_DIR, GliderBoostVfx.START_PREFIX, 1, GliderBoostVfx.FLAME_SURFACE_M)
	_check(jet.size() == 1 and jet[0].get_size() == Vector2(11, 64), "Unexpected cruise jet density")
	_check(boost.size() == 1 and boost[0].get_size() == Vector2(39, 128), "Unexpected boost density")
	var cached := GliderVfxFlipbook.load_texture_sequence(dir, prefix, 1, Vector2(PI * 0.1495, 1.997))
	_check(not cached.is_empty() and cached[0] == jet[0], "Cruise frames should be cached")


func _check_rendered_spacing(density: float) -> void:
	# A smooth ramp should form equally wide steps even when the same source
	# texture covers twice as much ground. Sample well inside the quad.
	var viewport := SubViewport.new()
	viewport.size = Vector2i.ONE * (4 * PIXELS_PER_METRE)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 4.0
	camera.position.z = 5.0
	viewport.add_child(camera)
	var ramp := Image.create(256, 1, false, Image.FORMAT_RGBA8)
	for x in 256:
		ramp.set_pixel(x, 0, Color(x / 255.0, 1.0, 0.0))
	var material := ShaderMaterial.new()
	material.shader = BURN
	material.set_shader_parameter(&"albedo_tex", ImageTexture.create_from_image(ramp))
	material.set_shader_parameter(&"color_tint", Vector3.ONE)
	var quad := MeshInstance3D.new()
	quad.mesh = QuadMesh.new()
	quad.material_override = material
	viewport.add_child(quad)
	for diameter in [2.0, 4.0]:
		quad.scale = Vector3.ONE * diameter
		material.set_shader_parameter(&"diameter_m", diameter)
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		var center := viewport.size.x / 2
		var edges := 0
		for x in range(center - 100, center + 100):
			if absf(image.get_pixel(x, center).r - image.get_pixel(x - 1, center).r) > 0.008:
				edges += 1
		var expected := roundi(200.0 * density / PIXELS_PER_METRE)
		_check(absi(edges - expected) <= 1, "On a %s m quad, measured %d texel edges, expected %d" % [diameter, edges, expected])
		print("Ground mark edges on %s m quad: %d" % [diameter, edges])

	# Both channels use the same quad. Repeat the ramps to separate
	# neighbouring levels even on an 8-bit render target.
	var probe := ShaderMaterial.new()
	probe.shader = Shader.new()
	probe.shader.code = """
shader_type spatial;
render_mode unshaded;
#include "res://shaders/vfx_pixels.gdshaderinc"
void fragment() {
	vec2 size_m = vec2(length(MODEL_MATRIX[0].xyz));
	float soft = vfx_uv(UV, size_m, VFX_SOFT_TEXELS_PER_M).x;
	float fine = vfx_uv(UV, size_m, VFX_FINE_TEXELS_PER_M).x;
	ALBEDO = vec3(fract(soft * 4.0), fract(fine * 4.0), 0.0);
}
"""
	quad.material_override = probe
	for width in [0.5, 1.0, 2.0, 4.0]:
		camera.size = width
		quad.scale = Vector3.ONE * width
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		var steps := Vector2i.ZERO
		var y := image.get_height() / 2
		for x in range(1, image.get_width()):
			var delta := image.get_pixel(x, y) - image.get_pixel(x - 1, y)
			steps.x += int(absf(delta.r) > 0.004)
			steps.y += int(absf(delta.g) > 0.004)
		var expected := Vector2(24, 48) * float(width)
		_check(absf(steps.x - expected.x) <= 1 and absf(steps.y - expected.y) <= 1,
			"On a %s m effect, measured %s steps, expected %s" % [width, steps, expected])
		print("Soft and fine grid steps on %s m effect: %s" % [width, steps])
	viewport.queue_free()
