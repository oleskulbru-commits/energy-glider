extends SceneTree

const SandParticleVfxScript := preload("res://scripts/vfx/sand_particle_vfx.gd")
const Density := preload("res://scripts/materials/texel_density.gd")
const Preset = SandParticleVfx.BurstPreset
const GliderScene := preload("res://scenes/player/glider.tscn")

var _failed := false


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	if DisplayServer.get_name() != "headless":
		await _verify_particle_alpha()
		await _verify_sand_spacing()
	var material := SandParticleVfxScript.material_for_emitter()
	_fail_unless(material.shader == preload("res://shaders/sand_particle.gdshader"),
		"Sand should use the particle shader")
	_fail_unless(material.get_shader_parameter("sand_noise") == WindStreaks.SAND_NOISE,
		"Wind and ground dust should use the same noise")
	var noise := WindStreaks.SAND_NOISE
	_fail_unless(noise.generate_mipmaps and noise.get_width() >> 2 == 128 and noise.get_height() >> 2 == 128,
		"Sand needs a 128 x 128 second mip level")
	_fail_unless(material.get_shader_parameter("puff") == preload("res://assets/vfx/effect_textures/radial_smoke_puff.png"),
		"Particle silhouettes should still use the sand puff")
	_fail_unless(SandParticleVfxScript.emitter_quad_mesh().material == material,
		"CPU ground blasts should share the sand material")
	for preset in [Preset.LIGHT, Preset.HEAVY, Preset.MG, Preset.DEATH, Preset.CLIMB, Preset.EXPLOSION]:
		var burst_root := SandParticleVfxScript.burst_scene(preset).instantiate()
		root.add_child(burst_root)
		var burst := burst_root.get_node("SandBurst") as GPUParticles3D
		var simulation := burst.process_material
		var count := burst.amount
		var lifetime := burst.lifetime
		SandParticleVfxScript.configure_gpu_burst(burst)
		_fail_unless((burst.draw_pass_1 as QuadMesh).material == material,
			"%s should share the sand material" % burst_root.name)
		_fail_unless(not burst.get_instance_shader_parameter(&"expanding_wake"),
			"%s should keep its authored puff mask" % burst_root.name)
		_fail_unless(burst.process_material == simulation and burst.amount == count and burst.lifetime == lifetime,
			"%s should preserve the authored particles" % burst_root.name)
		burst_root.queue_free()

	var glider := GliderScene.instantiate() as GliderPlayer
	glider.freeze = true
	# Drawing the rider in this short test can stall renderer shutdown.
	# All three dust emitters are outside the Visual subtree.
	glider.get_node("Visual").hide()
	var controls := GliderInput.new()
	controls.name = "GliderInput"
	glider.add_child(controls)
	root.add_child(glider)
	glider.set_physics_process(false)
	# This short test ends before the audio thread can release the engine loops.
	glider.get_node("HoverboardAudio").set_process(false)
	await process_frame
	var impact := glider.get_node("ImpactDust") as GPUParticles3D
	var hover := glider.get_node("HoverDust/Stream") as GPUParticles3D
	var wake := glider.get_node("HoverDust/Wake") as GPUParticles3D
	_fail_unless(impact != null, "Glider missing ImpactDust GPUParticles3D")
	_fail_unless(hover != null, "Glider missing HoverDust/Stream GPUParticles3D")
	SandParticleVfxScript.configure_gpu_impact_dust(impact)
	_fail_unless(is_equal_approx(impact.get_instance_shader_parameter(&"density_scale"), SandParticleVfx.glider_landing.density),
		"Touchdown should use its own short burst density")
	for label_and_emitter in [
		["ImpactDust", impact],
		["HoverDust/Stream", hover],
		["HoverDust/Wake", wake],
	]:
		var label: String = label_and_emitter[0]
		var emitter: GPUParticles3D = label_and_emitter[1]
		var quad := emitter.draw_pass_1 as QuadMesh
		_fail_unless(quad != null, "%s should use a QuadMesh draw pass" % label)
		_fail_unless(quad.material == material, "%s should use the shared sand material" % label)
		var expands: bool = emitter.get_instance_shader_parameter(&"expanding_wake") == true
		_fail_unless(expands == (emitter == wake),
			"Only the lingering glider wake should change its outline as it grows")
	_fail_unless(
		impact.process_material is ParticleProcessMaterial,
		"ImpactDust should use ParticleProcessMaterial"
	)
	_fail_unless(
		hover.process_material is ParticleProcessMaterial,
		"HoverDust should use ParticleProcessMaterial"
	)
	var hover_proc := hover.process_material as ParticleProcessMaterial
	_fail_unless(hover_proc.particle_flag_align_y, "Hover dust should align Y to velocity")
	_fail_unless(hover_proc.particle_flag_rotate_y, "Hover dust should rotate around Y")
	_fail_unless(is_equal_approx(hover_proc.color.a, 0.32) and hover.amount == 192,
			"Hover dust should use one fixed pool of 192 puffs")
	_fail_unless(is_equal_approx(hover.amount * hover.amount_ratio, 128.0) and hover.explosiveness == 0.0,
			"Start with a continuous 128-particle cruise trail")
	var taper := hover_proc.scale_curve as CurveTexture
	_fail_unless(hover_proc.scale_max <= 0.45 and taper != null and taper.curve.sample(1.0) < 0.2,
			"Limit transparent overdraw and shrink fading puffs near the chase camera")
	var fade := (hover_proc.color_ramp as GradientTexture1D).gradient
	_fail_unless(is_equal_approx(fade.get_offset(2) * hover.lifetime, 0.205) and fade.get_color(2).a == 0.0,
			"The denser trail should still fade out in 205 ms")
	var impact_proc := impact.process_material as ParticleProcessMaterial
	_fail_unless(is_equal_approx(impact_proc.color.a, 0.75) and impact.amount == 24
			and is_equal_approx(impact.lifetime, 1.0), "Landing dust should retain its own stronger burst")
	_fail_unless(not wake.local_coords and wake.amount <= 48 and wake.lifetime > 1.0
			and wake.get_instance_shader_parameter(&"camera_clearance") > 0.0,
			"Leave a small, world-space dust wake with a clear chase camera")
	var wake_proc := wake.process_material as ParticleProcessMaterial
	var growth := (wake_proc.scale_curve as CurveTexture).curve
	var wake_fade := (wake_proc.color_ramp as GradientTexture1D).gradient
	_fail_unless(growth.sample(0.75) > growth.sample(0.1) and wake_fade.sample(1.0).a == 0.0,
			"The wake should expand and dissipate behind the rider")
	await _verify_hover_spray(glider, hover, wake)
	glider.queue_free()
	# Finish the physics step and release the spray before renderer shutdown.
	await process_frame

	var trail_host := Node3D.new()
	root.add_child(trail_host)
	var trail := SandParticleVfxScript.create_missile_smoke_trail(
		trail_host,
		SandParticleVfxScript.material_for_rocket_trail(),
		SandParticleVfxScript.ROCKET_TRAIL_COLOR
	)
	_fail_unless(trail is GPUParticles3D, "Missile smoke trail should be GPUParticles3D")
	_fail_unless(trail.amount == 72, "Missile smoke trail should keep 72 particles")
	_fail_unless(
		trail.process_material is ParticleProcessMaterial,
		"Missile smoke trail should use ParticleProcessMaterial"
	)
	var trail_quad := trail.draw_pass_1 as QuadMesh
	_fail_unless(trail_quad != null, "Missile smoke trail should use a QuadMesh draw pass")
	_assert_smoke_material(trail_quad.material as StandardMaterial3D, "missile smoke trail")
	var second := SandParticleVfxScript.create_missile_smoke_trail(trail_host, null)
	var drone := SandParticleVfxScript.create_missile_smoke_trail(
		trail_host,
		SandParticleVfxScript.material_for_drone_missile_trail(),
		SandParticleVfxScript.DRONE_TRAIL_COLOR
	)
	_fail_unless(second != trail and second.process_material == trail.process_material,
		"Rockets should share particle settings while keeping separate emitters")
	_fail_unless((second.draw_pass_1 as QuadMesh).material == trail_quad.material,
		"Default rocket trails should reuse their draw material")
	_fail_unless(drone.process_material != trail.process_material,
		"Drone trails should keep their own color gradient")
	trail_host.queue_free()

	var flame_host := Node3D.new()
	root.add_child(flame_host)
	var flame_trail := SandParticleVfxScript.create_debris_flame_trail(flame_host, 1.0)
	_fail_unless(flame_trail is GPUParticles3D, "Debris flame trail should be GPUParticles3D")
	_fail_unless(flame_trail.name == "FlameTrail", "Debris flame trail node should be named FlameTrail")
	_fail_unless(
		flame_trail.amount == SandParticleVfxScript.DEBRIS_FLAME_AMOUNT,
		"Debris flame trail should keep %d particles"
		% SandParticleVfxScript.DEBRIS_FLAME_AMOUNT
	)
	_fail_unless(
		flame_trail.process_material is ParticleProcessMaterial,
		"Debris flame trail should use ParticleProcessMaterial"
	)
	var flame_quad := flame_trail.draw_pass_1 as QuadMesh
	_fail_unless(flame_quad != null, "Debris flame trail should use a QuadMesh draw pass")
	_assert_flame_material(flame_quad.material as ShaderMaterial, "fire_v1_vfx.png")
	_assert_flame_material(SandParticleVfxScript.material_for_laser_impact(), "fire_v2_vfx.png")
	flame_host.queue_free()

	if _failed:
		return
	print("Sand material parity verification passed.")
	quit(0)


func _verify_hover_spray(glider: GliderPlayer, stream: GPUParticles3D, wake: GPUParticles3D) -> void:
	var ground := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = WorldBoundaryShape3D.new()
	ground.add_child(collider)
	ground.rotation.z = 0.15
	root.add_child(ground)
	var dust := stream.get_parent() as HoverDust
	var proc := stream.process_material as ParticleProcessMaterial
	glider.position.y = GliderPhysics.BASE_HEIGHT + GliderPlayer.BOARD_BOTTOM_OFFSET
	glider.velocity = Vector3.BACK * GliderPhysics.FLAT_MAX_SPEED
	await physics_frame
	dust._physics_process(0.0)
	var width := proc.emission_box_extents.x
	var kick := proc.initial_velocity_max
	var cruise_alpha := proc.color.a
	_fail_unless(is_equal_approx(stream.get_instance_shader_parameter(&"density_scale"), 6.5)
			and is_equal_approx(wake.get_instance_shader_parameter(&"density_scale"), 0.85),
			"Keep the lingering wake lighter than the cruising spray")
	_fail_unless(is_equal_approx(stream.amount * stream.amount_ratio, 128.0),
			"Cruising at full speed should still emit 128 particles")
	_fail_unless(wake.emitting and wake.amount_ratio == 1.0, "Cruising should leave a full wake")
	_fail_unless(stream.get_instance_shader_parameter(&"sand_soil") == SandParticleVfx.hover.soil,
			"Cruise should use the rider's sand colour")
	_fail_unless(stream.emitting and dust.global_basis.x.dot(ground.global_basis.x) > 0.99,
			"Spray should follow the slope across the board")
	Input.action_press("boost")
	dust._physics_process(0.0)
	_fail_unless(stream.process_material == proc and stream.amount == 192 and stream.amount_ratio == 1.0,
			"Boost should use all 192 particles in the same emitter")
	_fail_unless(is_equal_approx(proc.emission_box_extents.x, width + 0.30)
			and is_equal_approx(proc.initial_velocity_max, kick * 5.0 / 2.8),
			"Keep the existing boost width and kick at full speed")
	_fail_unless(stream.get_instance_shader_parameter(&"sand_fines") == SandParticleVfx.boost.dust,
			"Boost should brighten the suspended dust")
	_fail_unless(is_equal_approx(stream.get_instance_shader_parameter(&"density_scale"), 8.0)
			and is_equal_approx(wake.get_instance_shader_parameter(&"density_scale"), 0.85),
			"Boost should strengthen the spray independently of the wake")
	dust.surface_density = 0.5
	dust._physics_process(0.0)
	_fail_unless(is_equal_approx(proc.color.a, cruise_alpha * 0.5)
			and is_equal_approx(stream.get_instance_shader_parameter(&"density_scale"), 8.0),
			"Surface changes must preserve boost intensity")
	Input.action_release("boost")
	dust._physics_process(0.0)
	_fail_unless(is_equal_approx(stream.amount * stream.amount_ratio, 128.0)
			and is_equal_approx(proc.emission_box_extents.x, width) and is_equal_approx(proc.initial_velocity_max, kick),
			"Releasing boost should restore 128 particles and the cruise spray shape")
	_fail_unless(stream.get_instance_shader_parameter(&"sand_fines") == SandParticleVfx.hover.dust,
			"Releasing boost should restore the cruise palette")
	_fail_unless(is_equal_approx(stream.get_instance_shader_parameter(&"density_scale"), 6.5)
			and is_equal_approx(proc.color.a, cruise_alpha * 0.5),
			"Releasing boost must preserve surface attenuation")
	dust.surface_density = 1.0
	glider.velocity = Vector3.ZERO
	dust._physics_process(0.0)
	_fail_unless(stream.emitting and proc.color.a > 0.0 and proc.color.a < cruise_alpha * 0.30,
			"Hovering in place should leave only a faint spray")
	_fail_unless(not wake.emitting, "The wake should stop forming at rest")
	glider.velocity = Vector3.BACK * GliderPhysics.FLAT_MAX_SPEED
	glider._state = GliderPlayer.State.GLIDING
	glider.position.y = 2.0 + GliderPlayer.BOARD_BOTTOM_OFFSET
	dust._physics_process(0.0)
	_fail_unless(not stream.emitting and wake.emitting and wake.amount_ratio > 0.0 and wake.amount_ratio < 1.0,
			"A low glide should still lift fine dust after the heavy spray stops")
	glider.position.y += 2.0
	dust._physics_process(0.0)
	_fail_unless(not stream.emitting and not wake.emitting, "High glides should leave no fresh dust")
	ground.queue_free()


# Rendering is optional so the same suite can run with the headless driver.
# With the old material, even a particle with alpha zero was fully visible.
func _verify_particle_alpha() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(384, 128)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.0
	camera.position.z = 5.0
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color.BLACK
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color.WHITE
	viewport.add_child(camera)
	var puffs: Array[GPUParticles3D] = []
	for i in 3:
		var puff := GPUParticles3D.new()
		puff.amount = 1
		puff.position.x = (i - 1) * 2.0
		puff.lifetime = 3.0
		puff.preprocess = 0.3
		var proc := ParticleProcessMaterial.new()
		proc.gravity = Vector3.ZERO
		proc.color = Color(1, 1, 1, 0.5 * i)
		puff.process_material = proc
		SandParticleVfxScript.configure_gpu_emitter(puff)
		viewport.add_child(puff)
		puffs.append(puff)
		puff.restart()
	for frame in 12:
		await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	var transparent := image.get_pixel(64, 64).r
	var half := image.get_pixel(192, 64).r
	var solid := image.get_pixel(320, 64).r
	_fail_unless(transparent < 0.01 and half > transparent and solid > half,
			"Sand should respect transparent, partial and full particle alpha")
	# Freeze the age-dependent tint before comparing two densities.
	for puff in puffs:
		puff.speed_scale = 0.0
	SandParticleVfx.charger.apply_to(puffs[1])
	SandParticleVfx.charger.apply_to(puffs[2])
	for frame in 3:
		await RenderingServer.frame_post_draw
	var charging := viewport.get_texture().get_image()
	SandParticleVfx.charger_step.apply_to(puffs[2])
	for frame in 3:
		await RenderingServer.frame_post_draw
	var walking := viewport.get_texture().get_image()
	_fail_unless(walking.get_pixel(320, 64).r < charging.get_pixel(320, 64).r
			and absf(walking.get_pixel(192, 64).r - charging.get_pixel(192, 64).r) < 0.005,
			"Changing a charger to walking density should dim only its own spray")
	# An empty 64px mask isolates the procedural part of the wake. Small
	# puffs should still depend entirely on the mask, even with the flag on.
	var probe := puffs[2]
	var quad := probe.draw_pass_1 as QuadMesh
	var material := quad.material.duplicate() as ShaderMaterial
	var blank := Image.create_empty(64, 64, false, Image.FORMAT_RGBA8)
	material.set_shader_parameter(&"puff", ImageTexture.create_from_image(blank))
	quad.material = material
	probe.set_instance_shader_parameter(&"expanding_wake", true)
	var previous := 0.0
	for width in [1.0, 2.0, 4.0]:
		quad.size = Vector2.ONE * width
		for frame in 3:
			await RenderingServer.frame_post_draw
		var value := viewport.get_texture().get_image().get_pixel(320, 64).r
		_fail_unless(value < 0.01 if width == 1.0 else value > previous,
				"Wake mask should blend in as the puff outgrows its texture at %s m" % width)
		previous = value
	viewport.queue_free()


func _verify_sand_spacing() -> void:
	# Draw a ramp through the production sampling function. A laser cloud
	# eight times as wide as a glider puff should resolve eight times as many steps.
	var viewport := SubViewport.new()
	# Resolve both partial edge cells even for a 4 m cloud at rider density.
	viewport.size = Vector2i(1024, 64)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 1.0
	camera.position.z = 5.0
	viewport.add_child(camera)
	var quad := MeshInstance3D.new()
	quad.mesh = QuadMesh.new()
	quad.scale.x = 16.0
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = """
shader_type spatial;
render_mode unshaded;
#include "res://shaders/sand_pixels.gdshaderinc"
uniform float width_m;
void fragment() {
	// Repeat the ramp to keep adjacent steps distinct in an 8-bit capture.
	ALBEDO = vec3(fract(sand_particle_uv(UV, vec2(width_m)).x * 8.0));
}
"""
	quad.material_override = material
	viewport.add_child(quad)
	await _measure_sand_grid(viewport, material, 48.0)
	material.set_shader_parameter(&"close_up_texels_per_m", Density.CHARACTER)
	await _measure_sand_grid(viewport, material, Density.CHARACTER)
	viewport.queue_free()


func _measure_sand_grid(viewport: SubViewport, material: ShaderMaterial, density: float) -> void:
	for width in [0.5, 1.0, 2.0, 4.0]:
		material.set_shader_parameter(&"width_m", width)
		await RenderingServer.frame_post_draw
		var image := viewport.get_texture().get_image()
		var steps := 0
		for x in range(1, image.get_width()):
			if absf(image.get_pixel(x, 32).r - image.get_pixel(x - 1, 32).r) > 0.004:
				steps += 1
		print("Sand grid at %s texels/m over %s m measured %d steps" % [density, width, steps])
		_fail_unless(absf(steps - width * density) <= 1.0,
				"Sand grid deviated from %s texels/m on a %s m particle" % [density, width])


func _assert_flame_material(material: ShaderMaterial, texture_name: String) -> void:
	_fail_unless(material != null, "Fire particles need the shared flame material")
	if material == null:
		return
	var texture := material.get_shader_parameter(&"fire_tex") as Texture2D
	_fail_unless(texture != null and texture.resource_path.ends_with(texture_name),
		"Fire particle should retain its original mask " + texture_name)
	_fail_unless(material.shader == preload("res://shaders/fire_particle.gdshader"),
		"Debris and laser fire should use the same fire shader")
	_fail_unless(material.shader.code.contains("blend_mix") and material.shader.code.contains("unshaded"),
		"Overlapping flames should composite at a consistent brightness")
	_fail_unless(is_equal_approx(material.get_shader_parameter(&"proximity_fade_distance"),
		SandParticleVfxScript.PROXIMITY_FADE_DISTANCE), "Fire must fade at the terrain surface")


func _assert_smoke_material(material: StandardMaterial3D, label: String) -> void:
	_fail_unless(material != null, "%s should have a StandardMaterial3D" % label)
	_fail_unless(material.rim_enabled, "%s should enable rim lighting" % label)
	_fail_unless(
		is_equal_approx(material.rim, SandParticleVfxScript.RIM),
		"%s rim should match the smoke preset (got %.3f, expected %.3f)"
		% [label, material.rim, SandParticleVfxScript.RIM]
	)
	_fail_unless(
		is_equal_approx(material.rim_tint, SandParticleVfxScript.RIM_TINT),
		"%s rim tint should match the smoke preset (got %.3f, expected %.3f)"
		% [label, material.rim_tint, SandParticleVfxScript.RIM_TINT]
	)
	_fail_unless(material.rim_texture != null, "%s should assign rim texture" % label)
	_fail_unless(material.proximity_fade_enabled, "%s should enable proximity fade" % label)
	_fail_unless(
		is_equal_approx(
			material.proximity_fade_distance,
			SandParticleVfxScript.PROXIMITY_FADE_DISTANCE
		),
		"%s proximity fade distance should match the smoke preset (got %.3f, expected %.3f)"
		% [label, material.proximity_fade_distance, SandParticleVfxScript.PROXIMITY_FADE_DISTANCE]
	)


func _fail_unless(condition: bool, message: String) -> void:
	if condition:
		return
	_failed = true
	push_error(message)
	quit(1)
