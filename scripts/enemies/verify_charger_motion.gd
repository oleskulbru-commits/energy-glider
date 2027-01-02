extends SceneTree

## Run with --headless --script res://scripts/enemies/verify_charger_motion.gd
const CHARGER := preload("res://scenes/enemies/crawler/charger_pill.tscn")
const CRAWLER := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
const PLAYER := ^"Visual/Model/AnimationPlayer"
const DT := 1.0 / 60.0

var _charger: ChargerPill
var _target: Node3D
var _player: AnimationPlayer
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var crawler := CRAWLER.instantiate()
	_check(not crawler.get_node(PLAYER).has_animation_library(&"charger"), "Crawler inherited charger clips")
	var controller := crawler.get_node("Visual/CrawlerAnimController") as CrawlerAnimController
	_check(controller.climb_animation == &"Crawler_ClimbUp" and crawler.get_node(PLAYER).has_animation(&"Crawler_Bite"),
		"Ordinary crawler lost its own animation library")
	crawler.free()
	var terrain := TerrainManager.new()
	terrain.stream_chunks = false
	root.add_child(terrain)
	_target = Node3D.new()
	root.add_child(_target)
	_charger = CHARGER.instantiate()
	root.add_child(_charger)
	_charger.set_physics_process(false)
	_player = _charger.get_node(PLAYER)
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_verify_clips()
	_charger.configure(terrain, _target)
	await _verify_emergence()
	await _verify_first_stride()
	# Start the warning just before a walking footfall. Both clips cross a
	# contact key during the blend, but only the windup should kick up sand.
	_tick(19.0, 20)
	var steps := _count_steps()
	_tick(18.4, 8)
	_expect(&"charger/Windup")
	await process_frame
	await process_frame
	_check(_count_steps() == steps + 1, "Crossfade missed or doubled the windup impact")
	_check(is_equal_approx(_charger.velocity.length(), 6.0), "Warning changed walk speed")
	# Cancel immediately after the right foot lands and give the walk time to resume.
	_tick(18.4, 8)
	await process_frame
	_tick(19.0, 5)
	_expect(&"charger/HeavyWalk")
	await process_frame
	_check(_count_steps() == steps + 2, "Windup cancellation missed or repeated the right footfall")
	_tick(18.4)
	_expect(&"charger/Windup")
	_tick(18.4, 48)
	_expect(&"charger/HeavyWalk")
	_tick(15.01)
	_expect(&"charger/HeavyWalk")
	_tick(14.99)
	_expect(&"charger/Charge")
	_check(is_equal_approx(_charger.velocity.length(), 12.0), "Charge speed changed")
	_tick(22.0, 6)
	var phase := _player.current_animation_position
	_charger.apply_stun(0.15)
	_tick(22.0, 4)
	_check(is_equal_approx(_player.current_animation_position, phase), "Stunned charger kept running")
	_tick(22.0, 7)
	_expect(&"charger/Charge")
	_check(_player.current_animation_position > phase, "Charge failed to resume")
	# Just short of the 3 s linger, then into and past the 0.45 s slowdown.
	_tick(22.0, 160)
	_expect(&"charger/Charge")
	_tick(22.0, 7)
	_expect(&"charger/Recovery")
	_tick(22.0, 26)
	_expect(&"charger/HeavyWalk")
	_charger.set_move_speed(9.0)
	_tick(22.0)
	_expect(&"charger/HeavyWalk", 1.5)
	_tick(14.9)
	_expect(&"charger/Charge", 1.5)
	_charger.set_move_speed(0.0)
	_tick(14.9)
	_expect(&"charger/Idle")
	_tick(14.9, 15)
	_charger.set_move_speed(SwarmPill.DEFAULT_SPEED)
	_verify_charge_blend()
	await process_frame
	if not _failed:
		print("Charger motion verification passed.")
	quit(1 if _failed else 0)


func _tick(distance: float, frames := 1) -> void:
	for i in frames:
		_target.global_position = _charger.global_position + Vector3.FORWARD * distance
		_charger._physics_process(DT)
		_player.advance(DT)


func _verify_emergence() -> void:
	var climb := _player.get_animation(&"charger/ClimbUp")
	var original := _player.get_animation(&"Crawler_ClimbUp")
	_check(is_equal_approx(original.length, 35.0 / 30.0), "Ordinary crawler climb timing changed")
	_expect(&"charger/ClimbUp")
	_check(is_zero_approx(_player.current_animation_position), "Charger skipped the start of its climb")
	_check(climb.loop_mode == Animation.LOOP_NONE and is_equal_approx(climb.length, 70.0 / 30.0),
		"Charger must play the entire 2.33-second climb once")
	_check(is_equal_approx(climb.length - original.length, EnemyStreamSpawner.CHARGER_LEAD_SEC),
		"Charger spawn lead must match the extra animation time")
	_check(not _charger._anim.is_processing(), "Climb timer would double the keyed sand bursts")
	_verify_fangs(climb)
	_verify_plant(climb, 0.41 * climb.length, 0.84 * climb.length, 0.0)
	_verify_plant(climb, 0.41 * climb.length, 0.84 * climb.length, 0.0, "FrontArmIK.R")
	var start := _charger.global_position
	var climb_ticks := roundi(climb.length / DT)
	var plant_ticks := roundi(0.41 * climb_ticks)
	_tick(19.0, plant_ticks)
	await process_frame
	await process_frame
	var left := false
	var right := false
	for node in root.get_children():
		if node is SandImpactDust:
			left = left or node.global_position.x < start.x - 4.0
			right = right or node.global_position.x > start.x + 4.0
	_check(left and right, "Missing sand at one or both foreleg plants")
	_tick(19.0, climb_ticks - plant_ticks - 1)
	_check(_charger._is_spawn_active() and _charger.global_position.is_equal_approx(start),
		"Charger started moving before the climb finished")
	_player.advance(DT)
	_check(not _charger._is_spawn_active(), "Charger stayed gated after the full climb")
	_check(_player.assigned_animation == &"charger/ClimbUp", "A different clip interrupted the final climb pose")


func _verify_first_stride() -> void:
	var rig := _charger.get_node("Visual/Model/Crawler_Skeleton/Skeleton3D") as Skeleton3D
	var foot := rig.find_bone("FrontArmIK.R")
	var rest := rig.get_bone_pose_position(foot)
	_tick(19.0, 4)
	_expect(&"charger/HeavyWalk")
	# The right leg must be lifting partway from rest into the first swing.
	var walk := _player.get_animation(&"charger/HeavyWalk")
	var track := walk.find_track(^"Crawler_Skeleton/Skeleton3D:FrontArmIK.R", Animation.TYPE_POSITION_3D)
	var swing := walk.position_track_interpolate(track, _player.current_animation_position)
	var blended := rig.get_bone_pose_position(foot)
	_check(blended.y > rest.y + 0.05 and blended.y < swing.y - 0.1,
		"First stride skipped the blend from the planted climb pose")
	_tick(19.0, 10)
	await process_frame
	await process_frame
	_check(_count_steps() == 1, "Expected one sand burst at the first planted leg")


func _count_steps() -> int:
	var count := 0
	for node in root.get_children():
		if node is SandImpactDust and absf(node.global_position.x - _charger.global_position.x) > 4.0:
			var density: float = node._burst.get_instance_shader_parameter(&"density_scale")
			if is_equal_approx(density, SandParticleVfx.charger_step.density):
				count += 1
	return count


func _verify_charge_blend() -> void:
	var rig := _charger.get_node("Visual/Model/Crawler_Skeleton/Skeleton3D") as Skeleton3D
	var foot := rig.find_bone("FrontArmIK.L")
	var rest := rig.get_bone_pose_position(foot)
	_tick(14.9, 4)
	_expect(&"charger/Charge")
	var travel := rig.get_bone_pose_position(foot).distance_to(rest)
	_check(travel > 0.1 and travel < 0.8, "Direct charge snapped from idle into the lunge")
	_check(is_equal_approx(_charger.velocity.length(), 12.0), "Blend delayed charge movement")


func _verify_clips() -> void:
	var walk := _player.get_animation(&"charger/HeavyWalk")
	var rush := _player.get_animation(&"charger/Charge")
	var windup := _player.get_animation(&"charger/Windup")
	var recovery := _player.get_animation(&"charger/Recovery")
	_check(walk.loop_mode == Animation.LOOP_LINEAR and rush.loop_mode == Animation.LOOP_LINEAR,
		"Both gaits must loop")
	_check(windup.loop_mode == Animation.LOOP_NONE and is_equal_approx(windup.length, ChargerPill.WINDUP_LEAD_SEC),
		"Windup must fit the warning window")
	_check(recovery.loop_mode == Animation.LOOP_NONE and is_equal_approx(recovery.length, ChargerPill.AGGRO_RAMP_SEC),
		"Recovery must fit the slowdown")
	var body := ^"Crawler_Skeleton/Skeleton3D:CrawlerBoby"
	var walk_track := walk.find_track(body, Animation.TYPE_POSITION_3D)
	var rush_track := rush.find_track(body, Animation.TYPE_POSITION_3D)
	_check(walk.position_track_interpolate(walk_track, 0.0).y >
		rush.position_track_interpolate(rush_track, 0.0).y + 0.3, "Charge lost its lowered stance")
	_verify_plant(walk, 0.12, 0.45, SwarmPill.DEFAULT_SPEED)
	var charge_speed := SwarmPill.DEFAULT_SPEED * ChargerPill.AGGRO_SPEED_MULT
	_verify_plant(rush, 0.20, 0.32, charge_speed)
	_verify_plant(rush, 0.70, 0.82, charge_speed, "FrontArmIK.R")
	_verify_sand_contact(walk, 0.18, 0.75)
	_verify_sand_contact(rush, 0.26, 1.15)
	for clip in [walk, rush, windup, recovery, _player.get_animation(&"charger/Idle")]:
		_verify_fangs(clip)


func _verify_sand_contact(clip: Animation, min_depth: float, min_lift: float) -> void:
	var rig := _charger.get_node("Visual/Model/Crawler_Skeleton/Skeleton3D") as Skeleton3D
	var scale_y := rig.global_basis.y.length()
	for leg in ["Front", "Mid", "Back"]:
		# Rig-local IK heights at first contact. The tapered mesh extends past each target.
		var contact_y := -0.78 if leg == "Front" else -0.80
		for side in ["L", "R"]:
			var foot := "%sArmIK.%s" % [leg, side]
			var path := NodePath("Crawler_Skeleton/Skeleton3D:" + foot)
			var track := clip.find_track(path, Animation.TYPE_POSITION_3D)
			if track < 0:
				_check(false, "%s missing %s" % [clip.resource_name, foot])
				continue
			var depth := 0.0
			var lift := 0.0
			for i in clip.track_get_key_count(track):
				var pos: Vector3 = clip.track_get_key_value(track, i)
				var height := (pos.y - contact_y) * scale_y
				depth = maxf(depth, -height)
				lift = maxf(lift, height)
			_check(depth >= min_depth and depth < 0.40 and lift >= min_lift,
				"%s %s sank %.2f m and lifted %.2f m" % [clip.resource_name, foot, depth, lift])


func _verify_plant(clip: Animation, start: float, end: float, speed: float, foot := "FrontArmIK.L") -> void:
	var rig := _charger.get_node("Visual/Model/Crawler_Skeleton/Skeleton3D") as Skeleton3D
	var track := clip.find_track(NodePath("Crawler_Skeleton/Skeleton3D:" + foot), Animation.TYPE_POSITION_3D)
	var a := rig.to_global(clip.position_track_interpolate(track, start))
	var b := rig.to_global(clip.position_track_interpolate(track, end))
	var travel := Vector3.FORWARD * speed * (end - start)
	_check(a.distance_to(b + travel) < 0.03, "%s planted foot slid" % clip.resource_name)


func _verify_fangs(clip: Animation) -> void:
	# The tips have skin weights on the IK targets. Rotations alone leave them behind.
	for side in ["L", "R"]:
		var path := NodePath("Crawler_Skeleton/Skeleton3D:Fang5.%s.001" % side)
		var track := clip.find_track(path, Animation.TYPE_POSITION_3D)
		if track < 0:
			_check(false, "%s missing fang target %s" % [clip.resource_name, side])
			continue
		var first := clip.position_track_interpolate(track, 0.0)
		var travel := 0.0
		for key in clip.track_get_key_count(track):
			travel = maxf(travel, first.distance_to(clip.track_get_key_value(track, key)))
		_check(travel > 0.25, "%s fang tip %s stayed pinned" % [clip.resource_name, side])


func _expect(clip: StringName, rate := 1.0) -> void:
	var speed := _player.get_playing_speed()
	_check(_player.current_animation == clip and is_equal_approx(speed, rate),
		"Expected %s at %s, got %s at %s" % [clip, rate, _player.current_animation, speed])


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
