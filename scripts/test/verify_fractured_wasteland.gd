extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_fractured_wasteland.gd
const Fixture := preload("res://scripts/test/terrain_fixture.gd")
const CourseScript := preload("res://scripts/test/fractured_wasteland_test.gd")
const Wasteland := preload("res://scripts/test/fractured_wasteland_terrain.gd")
const WastelandGlider := preload("res://scripts/test/fractured_wasteland_glider.gd")
var _course: CourseScript
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _run() -> void:
	await _verify_course()
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Fractured Wasteland audio survived teardown")
	if not _failed:
		print("Fractured wasteland verification passed.")
	quit(int(_failed))


func _verify_course() -> void:
	var scene := Fixture.fractured()
	root.add_child(scene)
	current_scene = scene
	_course = scene.get_node("SubViewport/Course")
	# The loading screen only waits for collision near spawn. The fissure
	# survey also probes the middle tower, several chunks farther west.
	var ready := false
	for frame in 1800:
		await process_frame
		if not _course.loading.visible and _course.terrain._collision_pending.is_empty():
			ready = true
			break
	if not ready:
		_check(false, "Fractured Wasteland terrain and collision did not finish loading")
		return
	_check_terrain_textures()
	_check(get_nodes_in_group("upgrade_tower").size() == 3, "Expected three towers")
	for tower in _course.towers:
		var p := tower.global_position
		var weight := 1.0 if tower.tower_index == 2 else 0.0
		_check(is_equal_approx(_course.terrain.region_at(p), weight), "Wrong terrain at " + tower.name)
		var y := _course.terrain.sample_height(p.x, p.z) + UpgradeTower.GROUND_OFFSET
		_check(absf(p.y - y) < 0.01, "Incorrect foundation height at " + tower.name)

	await physics_frame
	_check_fractures()
	await _cross_course()
	await _check_failed_jump_and_retry()
	await _check_clipped_landing()


func _check_terrain_textures() -> void:
	var terrain := _course.terrain as Wasteland
	var sand := terrain.sand_material as StandardMaterial3D
	var tile := sand.albedo_texture.get_size()
	var surface := terrain._surface
	var density := tile.x * sand.uv1_scale.x
	_check(surface.get_shader_parameter("sand") == sand.albedo_texture
		and is_equal_approx(surface.get_shader_parameter("sand_scale"), sand.uv1_scale.x),
		"Fractured rock must use the dune texel density")
	# Each rock pair covers a different distance at the same pixels per metre.
	var repeats := {"plate_color": 10.0, "plate_surface": 10.0, "cliff_color": 7.5, "cliff_surface": 7.5}
	for channel: String in repeats:
		var rock := surface.get_shader_parameter(channel) as Texture2D
		var data := rock.get_image() if rock else null
		_check(data != null and data.get_format() == Image.FORMAT_RGBA8 and data.has_mipmaps()
			and rock.get_size().is_equal_approx(Vector2.ONE * density * repeats[channel]),
			"Wrong size or missing packed mipmaps for " + channel)
	var plume := terrain._plume.material as ShaderMaterial
	for material: ShaderMaterial in [surface, plume]:
		for line in material.shader.code.split("\n"):
			if not line.begins_with("uniform sampler2D "):
				continue
			var parameter := line.get_slice(" ", 2)
			if repeats.has(parameter):
				_check(line.contains("filter_nearest_mipmap;"), parameter + " must use nearest mipmaps")
				continue
			var texture := material.get_shader_parameter(parameter) as Texture2D
			_check(texture != null and texture.get_size() == tile, parameter + " must match the sand tile")
			var sampler := "filter_nearest_mipmap;" if parameter in ["sand", "ripples"] else "filter_nearest;"
			_check(line.contains(sampler), parameter + " must use " + sampler)


func _check_fractures() -> void:
	# Check actual geometry, including the z = 0 chunk seam where a ray
	# grazing the triangle edge can miss the bottom of the shaft.
	var terrain := _course.terrain as Wasteland
	var space := _course.glider.get_world_3d().direct_space_state
	var gaps := 0
	var caps := 0
	for x in range(-1350, -1150):
		var p := Vector3(x, 220, 88)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p, p - Vector3.UP * 500.0, 1))
		if hit.is_empty():
			_check(false, "Missing terrain beneath %s" % p)
			return
		var height := terrain.sample_height(p.x, p.z)
		_check(absf(height - hit.position.y) < 0.01, "Surface disagrees with collider at %s" % p)
		var depth := terrain.lip_height(p.x, p.z) - height
		if depth > 170.0:
			gaps += 1
		elif absf(depth) < 1.0:
			caps += 1
	_check(gaps > 10 and caps > 60, "Expected solid plates and deep fissures")
	for z in [-0.00001, 0.0, 0.00001]:
		_check(terrain.sample_height(-1052.0, z) < -160.0, "False support over a crevasse")
	var retry := terrain.safe_checkpoint(Vector3(-1052, 0, 0))
	_check(absf(terrain.lip_height(retry.x, retry.z) - terrain.sample_height(retry.x, retry.z)) < 1.0,
		"Checkpoint still in the crack")


func _cross_course() -> void:
	var g := _course.glider
	var terrain := _course.terrain as Wasteland
	var finish := _course.towers[2].position.x
	var peak := 0.0
	# Use the normal jump action just before a lip. No teleport or velocity
	# changes during the crossing, including both transitions to sand.
	Input.action_press("move_forward")
	for tick in 7200:
		await physics_frame
		var p := g.global_position
		if g.is_run_ended() or p.x < finish:
			break
		peak = maxf(peak, g.velocity.y)
		if Input.is_action_pressed("jump"):
			Input.action_release("jump")
		elif g.is_grounded() and terrain.region_at(p) > 0.5:
			for offset in range(1, 4):
				var x := p.x - offset
				if terrain.lip_height(x, p.z) - terrain.sample_height(x, p.z) > Wasteland.OPEN_DROP:
					Input.action_press("jump")
					break
	Input.action_release("move_forward")
	Input.action_release("jump")
	_check(not g.is_run_ended() and g.global_position.x < finish, "Timed jumps did not reach Tower 3")
	_check(peak < 25.0, "A plate edge launched the glider")


func _retry() -> void:
	var approach := _course.towers[1].position.x + 220.0
	_course._jump_to(Vector3(approach, 0, 0))
	for frame in 300:
		await process_frame
		if not _course.loading.visible:
			break
	_check(not _course.loading.visible and not _course._fall.visible, "Retry overlay still active")
	_check(not _course.glider.is_run_ended() and _course.glider.is_grounded(), "Unsafe retry")


func _check_failed_jump_and_retry() -> void:
	var g := _course.glider as WastelandGlider
	await _retry()
	Input.action_press("move_forward")
	for tick in 480:
		await physics_frame
		if g.is_run_ended():
			break
	Input.action_release("move_forward")
	_check(g.get_end_reason() == "death" and _course._fall.visible, "Missed crossing did not kill the player")
	_check(g.fall_depth >= WastelandGlider.FATAL_DROP, "Glider died at the lip or never fell")
	for frame in 60:
		await physics_frame

	# The exact same opening must be clearable after a normal respawn.
	await _retry()
	var jumped := false
	var landed := false
	Input.action_press("move_forward")
	for tick in 320:
		await physics_frame
		if g.is_run_ended():
			break
		if not jumped and g.global_position.x < -1044.0:
			jumped = true
			Input.action_press("jump")
		elif jumped:
			Input.action_release("jump")
			if g.is_grounded() and g.global_position.x < -1058.0:
				landed = true
				break
	Input.action_release("jump")
	Input.action_release("move_forward")
	_check(landed, "Failed to jump the gap after retrying")


func _check_clipped_landing() -> void:
	# On the F6 seed this boost clips the far lip with the nose of the board.
	# It must either slip into the gap or carry on past the ledge.
	var g := _course.glider
	var site := Wasteland.PlateBuilder.plate_center(Vector2i(-43, -12), _course.terrain.world_seed)
	_course._jump_to(Vector3(site.x, 0.0, site.y))
	for frame in 300:
		await process_frame
		if not _course.loading.visible:
			break
	g.velocity = Vector3.LEFT * 25.0
	Input.action_press("move_forward")
	Input.action_press("boost")
	for frame in 360:
		await physics_frame
		if g.is_run_ended() or g.global_position.x < site.x - 60.0:
			break
	Input.action_release("move_forward")
	Input.action_release("boost")
	_check(g.get_end_reason() == "death" or g.global_position.x < site.x - 60.0,
		"Glider got stuck on the chipped rim")
