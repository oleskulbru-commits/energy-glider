extends SubViewport

## The title has its own clock and World3D. It can coexist with the paused
## game behind the loadout screen without driving the run or taking input.
const DISTANCE := 8.9
const BODY_OFFSET := 0.24943
const BALANCE_POINT := Vector3(0.11, 1.24, -0.40) # Rider's hips in the idle pose.
const PORTRAIT_TARGET := Vector3(0.075, 1.86, -0.26) # Eye line through the centre of Eve's goggles.
const PORTRAIT_DISTANCE := 1.42
const PORTRAIT_YAW := -62.0
# Godot keeps vertical FOV. Use a full-frame 36 mm gate cropped to 16:9,
# preserving that framing vertically on both ultrawide and narrower screens.
const SENSOR_HEIGHT_MM := 36.0 * 9.0 / 16.0
const PORTRAIT_LENS_MM := 85.0
const SKELETON := ^"Rider/Model/GliderRoot/Hero_Rig/Skeleton3D"
const GliderSand := preload("res://scripts/player/glider_sand.gd")
const LensMaterial := preload("res://scripts/rendering/lens_material.gd")

@onready var _camera: Camera3D = $Camera
@onready var _wide_rotation := _camera.rotation
@onready var _wide_fov := _camera.fov
@onready var _wide_lens_mm := SENSOR_HEIGHT_MM / (2.0 * tan(deg_to_rad(_wide_fov * 0.5)))
@onready var _wide_attributes := _camera.attributes
var _wide_position: Vector3
var _portrait_lens: CameraAttributesPractical
var _intro_progress := 1.0
@onready var _key: SpotLight3D = $PortraitKey
@onready var _bounce: SpotLight3D = $PortraitKey/CheekBounce
@onready var _reflection: SubViewport = $Reflection
@onready var _glass: MeshInstance3D = get_node(SKELETON).get_node("mixamorig_Head/Goggles/Lenses")
var _coating: ShaderMaterial
var _portrait_weight := 0.0
@onready var _wind: WindField = $WindField
@onready var _sand: WindStreaks = $WindStreaks
@onready var _clock: DayNightCycle = $DayNightCycle
@onready var _sun: DirectionalLight3D = $Sun
var _lens := LensMaterial.new()
@onready var _dunes: TerrainManager.DistantDunes = $Terrain/DistantDunes
@onready var _rider: Node3D = $Rider
@onready var _rest_pose := _rider.transform
@onready var _animation: AnimationTree = $Rider/AnimationTree
var _look := IdleLook.new()
var _motion: GliderSand.RiderWind
var _sail_motion: GliderSand.SailWind
var _seconds := 0.0
var has_frame := false


func _enter_tree() -> void:
	$WindStreaks._terrain = $Terrain
	$WindStreaks._wind_field = $WindField
	var board := $Rider/Model/GliderRoot/GliderBoard
	board.get_node("Glider_Headlights")._day_night = $DayNightCycle
	# No throttle or input in this shot. Avoid loading hundreds of jet frames.
	for child in board.get_children():
		if child.name.begins_with("HoverThruster"):
			child.free()
	board.get_node("ThrusterSocket/BoostVfxPivot").free()
	board.get_node("ThrusterSocket/ThrusterVfxPivot").free()
	$Rider/SailAnimController.free()
	_fix_idle_mast_loop($Rider/Model/AnimationPlayer)
	# Give only the rider a speed control. Leave the sail branch and gameplay tree alone.
	var tree := $Rider/AnimationTree as AnimationTree
	var blend := tree.tree_root.duplicate() as AnimationNodeBlendTree
	blend.disconnect_node(&"blend", 0)
	blend.add_node(&"idle_speed", AnimationNodeTimeScale.new())
	blend.connect_node(&"idle_speed", 0, &"body")
	blend.connect_node(&"blend", 0, &"idle_speed")
	tree.tree_root = blend


func _fix_idle_mast_loop(player: AnimationPlayer) -> void:
	# Eve_Idle resets the mast to its bind rotation for the first 1/30 s.
	# Match the closing key on a menu-only copy before the animation tree starts.
	var library := player.get_animation_library(&"").duplicate() as AnimationLibrary
	var idle := library.get_animation(&"Eve_Idle").duplicate() as Animation
	var track := idle.find_track(^"GliderRoot/SailPivot", Animation.TYPE_ROTATION_3D)
	if track < 0 or idle.track_get_key_count(track) < 2:
		return
	var last := idle.track_get_key_count(track) - 1
	idle.track_set_key_value(track, 0, idle.track_get_key_value(track, last))
	library.remove_animation(&"Eve_Idle")
	library.add_animation(&"Eve_Idle", idle)
	player.remove_animation_library(&"")
	player.add_animation_library(&"", library)


func _ready() -> void:
	_clock.remove_from_group(&"day_night_cycle")
	_wind.remove_from_group(&"wind_field")
	_clock.set_process(false)
	_wind.set_physics_process(false)
	_sand.set_process(false)
	$Rider/GliderAnimController.set_process(false)
	# Both legs should follow Eve_Idle. The riding targets are much farther apart.
	for path in [GliderFootIk.LEG_IK_LEFT, GliderFootIk.LEG_IK_RIGHT]:
		_rider.get_node(path).active = false
	_animation.get("parameters/body/playback").start("grounded")
	_animation.get("parameters/sail/playback").start("sail_up")
	_animation.advance(0.0)
	_animation.advance(1.2)
	var skeleton := get_node(SKELETON) as Skeleton3D
	# Use the portrait mesh's own skin before the wind shader reads it.
	var head := skeleton.get_node("Head") as MeshInstance3D
	head.mesh = preload("res://resources/meshes/glider_skin/menu_head.res")
	head.set_surface_override_material(0, null)
	GliderSand.finish_board($Rider/Model/GliderRoot/GliderBoard)
	var frame := GliderSand.finish_goggles(_glass.get_parent())
	frame.set_shader_parameter(&"portrait_finish", true)
	_motion = GliderSand.dress_rider(skeleton)
	# The wind material is unique to this rider. Keep its maps and animation.
	_motion.hair.shader = preload("res://shaders/menu_head.gdshader")
	# Keep the wind-driven attachment, with finer locks for the close-up.
	var wisps := skeleton.get_node("mixamorig_Head/LooseHair") as MeshInstance3D
	wisps.mesh = preload("res://resources/meshes/glider_skin/menu_wisps.res")
	(wisps.material_override as ShaderMaterial).set_shader_parameter(&"portrait_finish", true)
	var mast := $Rider/Model/GliderRoot/SailPivot/MastBase as MeshInstance3D
	GliderSand.finish_mast(mast)
	_sail_motion = GliderSand.rig_sail(mast)
	# The idle glider only catches ambient wind, seen almost face-on.
	_sail_motion.bow_amplitude = 0.115
	_sail_motion.ripple_amplitude = 0.078
	_level_idle_feet(skeleton)
	skeleton.add_child(_look)
	var towers := TitleTowers.new()
	towers.name = "Towers"
	add_child(towers)
	_frame_rider()
	size_changed.connect(_frame_rider)
	_advance(1.2)


func _level_idle_feet(skeleton: Skeleton3D) -> void:
	# The left sole rests on the deck, but the right sits about 2 cm inside it.
	# Eve_Idle only keys ankle rotations, so this position correction lasts the loop.
	var board := $Rider/Model/GliderRoot/GliderBoard as Node3D
	var up := (skeleton.global_basis.inverse() * board.global_basis.y).normalized()
	var left := skeleton.find_bone("mixamorig_LeftFoot")
	var right := skeleton.find_bone("mixamorig_RightFoot")
	var pose := skeleton.get_bone_global_pose(right)
	pose.origin += (skeleton.get_bone_global_pose(left).origin - pose.origin).project(up)
	skeleton.set_bone_global_pose(right, pose)


func _frame_rider() -> void:
	# Aim the standing rider's upper body at the right third, independent of aspect.
	var aspect := float(size.x) / maxf(1.0, size.y)
	var lateral := DISTANCE * tan(deg_to_rad(_wide_fov * 0.5)) * aspect / 3.0 - BODY_OFFSET
	var wide := Basis.from_euler(_wide_rotation)
	var back := wide.z.slide(Vector3.UP).normalized()
	# Keep her upper body centered vertically as the lens pitches down over the hill.
	var height := 1.69 - tan(_wide_rotation.x) * DISTANCE
	_wide_position = _rest_pose.origin + Vector3.UP * height + back * DISTANCE - wide.x * lateral
	_pose_camera()


func set_intro_progress(progress: float) -> void:
	_intro_progress = clampf(progress, 0.0, 1.0)
	if is_node_ready():
		_pose_camera()


func _light_portrait() -> void:
	# Keep the sail out of the key's shadow map and its highlights off the
	# lenses. Only this viewport's copy of Eve receives these light layers.
	var rig := get_node(SKELETON)
	var frame := _glass.get_parent() as MeshInstance3D
	var head := rig.get_node("Head") as MeshInstance3D
	for mesh: MeshInstance3D in [head, frame, rig.get_node("Body")]:
		mesh.layers |= _key.light_cull_mask
	head.layers |= _bounce.light_cull_mask
	var focus := _rest_pose.origin + PORTRAIT_TARGET - Vector3.UP * 0.045
	var angle := Basis.from_euler(Vector3(deg_to_rad(-24.0), deg_to_rad(PORTRAIT_YAW - 69.0), 0.0))
	_key.position = focus + angle.z * 1.18
	_key.look_at(focus)

	# The rim shades the cheekbone. Shape a small, soft triangle of reflected
	# light below it, anchored to the frame so it follows the idle animation.
	_bounce.reparent(frame, false)
	_bounce.position = Vector3(0.08, 9.78, 1.22)
	_bounce.look_at(frame.to_global(Vector3(0.176, 9.539, 0.6)), frame.global_basis.y.normalized())
	var mask := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var p := (Vector2(x, y) - Vector2(31.5, 31.5)) / 32.0
			var d := maxf(-p.y - 0.39, absf(p.x + p.y * 0.12) + p.y * 0.66 - 0.45)
			var light := 1.0 - smoothstep(-0.26, 0.20, d)
			mask.set_pixel(x, y, Color(light, light, light))
	mask.generate_mipmaps()
	_bounce.light_projector = ImageTexture.create_from_image(mask)

	# Capture the selected sky, tower and dunes once after terrain generation.
	# The reflection moves on the glass without rendering the world twice per frame.
	var west := _reflection.get_camera_3d()
	west.position = focus + Vector3.LEFT * 1.2
	var projection := west.get_camera_projection()
	_coating = ShaderMaterial.new()
	_coating.shader = preload("res://shaders/menu_goggles.gdshader")
	_coating.set_shader_parameter(&"landscape", _reflection.get_texture())
	_coating.set_shader_parameter(&"projection_scale", Vector2(projection.x.x, projection.y.y) * 0.5)
	if has_frame:
		_reflection.render_target_update_mode = SubViewport.UPDATE_ONCE


func _fade_portrait() -> void:
	_portrait_weight = 1.0 - smoothstep(0.10, 0.47, _intro_progress)
	if _portrait_weight > 0.0 and not _coating:
		_light_portrait()
	_key.visible = _portrait_weight > 0.0
	_bounce.visible = _key.visible
	_key.light_energy = 1.9 * _portrait_weight
	_bounce.light_energy = 0.94 * _portrait_weight
	_glass.material_overlay = _coating if _key.visible else null
	if _coating:
		_coating.set_shader_parameter(&"strength", 0.58 * _portrait_weight)


func _pose_camera() -> void:
	# The rider can breathe in the close-up, then turn to look out at the dunes.
	_fade_portrait()
	_look.horizon = smoothstep(0.05, 0.8, _intro_progress)
	_animation.set("parameters/idle_speed/scale", lerpf(0.12, 0.5, _look.horizon))
	if _intro_progress >= 1.0:
		_camera.position = _wide_position
		_camera.rotation = _wide_rotation
		_camera.fov = _wide_fov
		_camera.attributes = _wide_attributes
		return

	# Orbit on the open side of the sail. An exponential pullback keeps the
	# change in apparent size gentle during the close-up.
	var t := smoothstep(0.0, 1.0, _intro_progress)
	var target := _rest_pose.origin + PORTRAIT_TARGET
	var end := _wide_position - target
	var end_yaw := atan2(end.x, end.z)
	var yaw := lerpf(deg_to_rad(PORTRAIT_YAW), end_yaw, t)
	var radius := PORTRAIT_DISTANCE * pow(Vector2(end.x, end.z).length() / PORTRAIT_DISTANCE, t)
	var height := end.y * t
	_camera.position = target + Vector3(sin(yaw) * radius, height, cos(yaw) * radius)
	# Only pan toward the tower once we're past her profile.
	var pan := smoothstep(0.35, 1.0, t)
	_camera.rotation = Vector3(lerpf(-atan2(height, radius), _wide_rotation.x, pan),
			yaw + (_wide_rotation.y - end_yaw) * pan, 0.0)
	var lens_mm := lerpf(PORTRAIT_LENS_MM, _wide_lens_mm, smoothstep(0.15, 1.0, t))
	_camera.fov = rad_to_deg(2.0 * atan(SENSOR_HEIGHT_MM / (2.0 * lens_mm)))
	if _portrait_lens == null:
		_portrait_lens = _wide_attributes.duplicate() as CameraAttributesPractical
		_portrait_lens.dof_blur_far_enabled = true
		_portrait_lens.dof_blur_far_transition = 1.8
	_portrait_lens.dof_blur_far_distance = radius + 0.13
	_portrait_lens.dof_blur_amount = 0.13 * (1.0 - smoothstep(0.0, 0.55, t))
	_camera.attributes = _portrait_lens if t < 0.55 else _wide_attributes


func _idle_glider(t: float) -> void:
	# Favour the turn that opens up the space between the mast and her face.
	var sway := lerpf(0.08, 1.0, _look.horizon)
	var turn := sin(t * 0.68) + 0.14 * sin(t * 1.13)
	var yaw := deg_to_rad(-9.0 * turn - 3.0 * turn * turn) * sway
	var pitch := deg_to_rad(3.0 * sin(t * 1.03)) * sway
	var bank := deg_to_rad(2.0 * sin(t * 0.81) - 0.6 * sin(t * 1.42)) * sway
	var lift := 0.055 * sin(t * 1.70) * sway
	# Rock around her hips so the board moves under her and the camera stays still.
	var pose := _rest_pose.translated_local(BALANCE_POINT)
	pose.basis = Basis(Vector3.UP, yaw) * _rest_pose.basis * Basis.from_euler(Vector3(pitch, 0, bank))
	pose.origin.y += lift
	_rider.transform = pose.translated_local(-BALANCE_POINT)


func configure_lens() -> ShaderMaterial:
	_lens.configure()
	_lens.set_shader_parameter(&"title_lens", true)
	return _lens if _lens.enabled else null


func _advance_lens(delta: float, wind: Vector3) -> void:
	# The close-up stays clear until the orbit reveals the sunset. Keep the
	# title's faint coating independent of anything collected during a run.
	var wide := smoothstep(0.45, 0.92, _intro_progress)
	var sun := LensMaterial.sunlight(_camera, _sun.global_basis.z, wide * 1.25)
	_lens.set_shader_parameter(&"key_light", sun)
	_lens.set_shader_parameter(&"film", Vector4(0.21 * wide, 0.0, 0.0, 0.0))
	_lens.set_shader_parameter(&"motion", Vector4(0.17 * wide, 0.0, 0.0, 1.0 if _lens.allow_motion else 0.0))
	_lens.advance_wind(delta, _camera, wind * wide)


func _advance(delta: float) -> void:
	_wind._physics_process(delta)
	var wind := _wind.get_wind_at(_rider.global_position)
	_motion.advance(delta, wind)
	_sail_motion.advance(delta, _motion.get_airflow(), 1.0)
	# Let the sun settle behind the tower while the clouds keep moving.
	_clock._wind_seconds += delta
	var drift := 0.24 * (1.0 - exp(-_seconds / 0.95))
	_clock.time_normalized = (_clock.start_offset_sec + drift) / _clock.get_full_cycle_sec()
	_clock._apply_time_visuals()
	# The sunset points straight at Eve in the opening. Let the angled key
	# replace its frontal light until the camera clears her profile.
	_sun.light_energy *= 1.0 - 0.95 * _portrait_weight
	if _lens.enabled:
		_advance_lens(delta, wind)
	_sand._process(delta)
	# The fixed menu terrain has no streaming tick to update its horizon.
	_dunes.follow(_rest_pose.origin)


func _process(delta: float) -> void:
	if not has_frame:
		if not $Terrain.finish_build():
			return
		_sand._process(0.0)
		if _key.visible:
			_reflection.render_target_update_mode = SubViewport.UPDATE_ONCE
		render_target_update_mode = SubViewport.UPDATE_ONCE
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
		_reflection.render_target_update_mode = SubViewport.UPDATE_DISABLED
		has_frame = true
		return
	_seconds += delta
	_idle_glider(_seconds)
	_look.seconds = _seconds
	_animation.advance(delta)
	_advance(delta)
	render_target_update_mode = SubViewport.UPDATE_ONCE


func set_running(running: bool) -> void:
	set_process(running)
	render_target_update_mode = SubViewport.UPDATE_ONCE if running and has_frame else SubViewport.UPDATE_DISABLED


class TitleTowers extends OutpostSpawner:
	func _ready() -> void:
		var terrain := get_node("../Terrain") as TerrainManager
		# From the summit, later towers project above the distant terrain.
		# Frame just the first relay under the setting sun at its usual distance west.
		ridge_sample_radius_m = 0.0
		var west := LevelRunGenerator.DISTANCE_SCHEDULE_M[0]
		_spawn_one(Vector3(-west, 0.0, 145.0), terrain, false, 1)
		var tower := get_child(0)
		tower.remove_from_group(&"upgrade_tower")
		var visual := tower.get_node("OutpostVisual") as Node3D
		visual.get_node("TowerCollision").remove_from_group(&"tower_structure")
		# The fixed 34° lens resolves the antenna even a kilometre away.
		# Tuck the supports behind the simplified ridge in this shot.
		visual.position.y = -11.0
		visual.get_node("Horizon").hide()
		var approach := visual.get_node("Approach") as MeshInstance3D
		approach.visibility_parent = NodePath()
		approach.material_overlay = terrain.relay_horizon


## Add a glance along the horizon to the authored idle. The modifier runs
## after animation so the turn never accumulates or changes the gameplay rig.
class IdleLook extends SkeletonModifier3D:
	var seconds := 0.0
	var horizon := 1.0
	@onready var neck := get_skeleton().find_bone("mixamorig_Neck")
	@onready var head := get_skeleton().find_bone("mixamorig_Head")

	func _process_modification_with_delta(_delta: float) -> void:
		var skeleton := get_skeleton()
		if neck < 0 or head < 0:
			return
		var t := fposmod(seconds, 21.0)
		var glance := (smoothstep(2.4, 3.5, t) - smoothstep(11.8, 13.1, t)) * horizon
		var settle := (smoothstep(3.5, 4.1, t) - smoothstep(11.8, 13.1, t)) * horizon
		var dip := (smoothstep(2.45, 2.85, t) - smoothstep(2.9, 3.5, t)) * horizon
		var turn := -35.0 + 50.0 * glance - 3.5 * settle + 0.9 * sin(seconds * 1.4)
		var lift := lerpf(4.0, 7.5, horizon) - 6.0 * glance + 1.1 * sin(seconds * 1.2) - 2.2 * dip
		_turn(skeleton, neck, turn * 0.42)
		_turn(skeleton, head, turn * 0.58)
		var nod := Quaternion(Vector3.RIGHT, deg_to_rad(-lift))
		var tilt := deg_to_rad(1.2)
		if horizon < 1.0:
			# The goggle bridge follows the head's X axis. Counter the idle
			# roll in the portrait, then ease back into the wide shot's lean.
			var pose := skeleton.global_basis * skeleton.get_bone_global_pose(head).basis * Basis(nod)
			tilt = lerpf(-atan2(pose.x.y, pose.y.y), tilt, horizon)
		var lean := Quaternion(Vector3.BACK, tilt + deg_to_rad(-3.1 * glance + 0.35 * sin(seconds * 1.8)))
		skeleton.set_bone_pose_rotation(head, skeleton.get_bone_pose_rotation(head) * nod * lean)

	func _turn(skeleton: Skeleton3D, joint: int, degrees: float) -> void:
		var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(joint))
		var base := (skeleton.global_basis * parent.basis).orthonormalized()
		var rotation := Quaternion((base.inverse() * Vector3.UP).normalized(), deg_to_rad(degrees))
		skeleton.set_bone_pose_rotation(joint, rotation * skeleton.get_bone_pose_rotation(joint))
