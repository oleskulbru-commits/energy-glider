extends SubViewport

## The title has its own clock and World3D. It can coexist with the paused
## game behind the loadout screen without driving the run or taking input.
const DISTANCE := 8.9
const BODY_OFFSET := 0.24943
const BALANCE_POINT := Vector3(0.11, 1.24, -0.40) # Rider's hips in the idle pose.
const SKELETON := ^"Rider/Model/GliderRoot/Hero_Rig/Skeleton3D"
const GliderSand := preload("res://scripts/player/glider_sand.gd")

@onready var _camera: Camera3D = $Camera
@onready var _wind: WindField = $WindField
@onready var _sand: WindStreaks = $WindStreaks
@onready var _clock: DayNightCycle = $DayNightCycle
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
	_animation.set("parameters/idle_speed/scale", 0.5)
	var skeleton := get_node(SKELETON) as Skeleton3D
	_motion = GliderSand.dress_rider(skeleton)
	_sail_motion = GliderSand.rig_sail($Rider/Model/GliderRoot/SailPivot/MastBase)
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
	var lateral := DISTANCE * tan(deg_to_rad(_camera.fov * 0.5)) * aspect / 3.0 - BODY_OFFSET
	var back := _camera.basis.z.slide(Vector3.UP).normalized()
	# Keep her upper body centered vertically as the lens pitches down over the hill.
	var height := 1.69 - tan(_camera.rotation.x) * DISTANCE
	_camera.position = _rest_pose.origin + Vector3.UP * height + back * DISTANCE - _camera.basis.x * lateral


func _idle_glider(t: float) -> void:
	# Favour the turn that opens up the space between the mast and her face.
	var turn := sin(t * 0.68) + 0.14 * sin(t * 1.13)
	var yaw := deg_to_rad(-9.0 * turn - 3.0 * turn * turn)
	var pitch := deg_to_rad(3.0 * sin(t * 1.03))
	var bank := deg_to_rad(2.0 * sin(t * 0.81) - 0.6 * sin(t * 1.42))
	var lift := 0.055 * sin(t * 1.70)
	# Rock around her hips so the board moves under her and the camera stays still.
	var pose := _rest_pose.translated_local(BALANCE_POINT)
	pose.basis = Basis(Vector3.UP, yaw) * _rest_pose.basis * Basis.from_euler(Vector3(pitch, 0, bank))
	pose.origin.y += lift
	_rider.transform = pose.translated_local(-BALANCE_POINT)


func _advance(delta: float) -> void:
	_wind._physics_process(delta)
	_motion.advance(delta, _wind.get_wind_at(_rider.global_position))
	_sail_motion.advance(delta, _motion.get_airflow(), 1.0)
	# Let the sun settle behind the tower while the clouds keep moving.
	_clock._wind_seconds += delta
	var drift := 0.24 * (1.0 - exp(-_seconds / 0.95))
	_clock.time_normalized = (_clock.start_offset_sec + drift) / _clock.get_full_cycle_sec()
	_clock._apply_time_visuals()
	_sand._process(delta)
	# The fixed menu terrain has no streaming tick to update its horizon.
	_dunes.follow(_rest_pose.origin)


func _process(delta: float) -> void:
	if not has_frame:
		if not $Terrain.finish_build():
			return
		_sand._process(0.0)
		render_target_update_mode = SubViewport.UPDATE_ONCE
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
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
	@onready var neck := get_skeleton().find_bone("mixamorig_Neck")
	@onready var head := get_skeleton().find_bone("mixamorig_Head")

	func _process_modification_with_delta(_delta: float) -> void:
		var skeleton := get_skeleton()
		if neck < 0 or head < 0:
			return
		var t := fposmod(seconds, 21.0)
		var glance := smoothstep(2.4, 3.5, t) - smoothstep(11.8, 13.1, t)
		var settle := smoothstep(3.5, 4.1, t) - smoothstep(11.8, 13.1, t)
		var dip := smoothstep(2.45, 2.85, t) - smoothstep(2.9, 3.5, t)
		var turn := -35.0 + 50.0 * glance - 3.5 * settle + 0.9 * sin(seconds * 1.4)
		var lift := 7.5 - 6.0 * glance + 1.1 * sin(seconds * 1.2) - 2.2 * dip
		var tilt := 1.2 - 3.1 * glance + 0.35 * sin(seconds * 1.8)
		_turn(skeleton, neck, turn * 0.42)
		_turn(skeleton, head, turn * 0.58)
		var nod := Quaternion(Vector3.RIGHT, deg_to_rad(-lift))
		var lean := Quaternion(Vector3.BACK, deg_to_rad(tilt))
		skeleton.set_bone_pose_rotation(head, skeleton.get_bone_pose_rotation(head) * nod * lean)

	func _turn(skeleton: Skeleton3D, joint: int, degrees: float) -> void:
		var parent := skeleton.get_bone_global_pose(skeleton.get_bone_parent(joint))
		var base := (skeleton.global_basis * parent.basis).orthonormalized()
		var rotation := Quaternion((base.inverse() * Vector3.UP).normalized(), deg_to_rad(degrees))
		skeleton.set_bone_pose_rotation(joint, rotation * skeleton.get_bone_pose_rotation(joint))
