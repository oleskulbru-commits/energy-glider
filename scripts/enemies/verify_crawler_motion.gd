extends SceneTree

## Run with --headless --script res://scripts/enemies/verify_crawler_motion.gd
const CRAWLER := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
const DT := 1.0 / 60.0

class Rider extends Node3D:
	var hits := 0

	func queue_knockback(_impulse: Vector3) -> void:
		hits += 1

var _crawler: SwarmPill
var _rider := Rider.new()
var _player: AnimationPlayer
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var terrain := TerrainManager.new()
	terrain.stream_chunks = false
	root.add_child(terrain)
	root.add_child(_rider)
	_crawler = CRAWLER.instantiate()
	root.add_child(_crawler)
	_crawler.set_physics_process(false)
	_player = _crawler.get_node("Visual/Model/AnimationPlayer")
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_crawler.configure(terrain, _rider)
	_verify_gait()
	_expect(&"Crawler_ClimbUp")
	var origin := _crawler.global_position
	_tick(69)
	_check(_crawler._is_spawn_active() and origin.is_equal_approx(_crawler.global_position),
		"Crawler moved before finishing its climb")
	await process_frame
	await process_frame
	_check(_dust_count() == 9, "Climb did not trigger exactly the keyed sand bursts")
	_tick(3)
	_expect(&"Crawler_Forward")
	_check(not _crawler._is_spawn_active(), "Climb held the crawler past 35 frames at 30 fps")
	_tick(96)
	await process_frame
	await process_frame
	_check(_dust_count() == 11, "Expected two more impacts in one full scuttle loop")

	_crawler.set_move_speed(9.0)
	_tick(1)
	_expect(&"Crawler_Forward", 1.5)
	_crawler.set_move_speed(0.0)
	_tick(1)
	_expect(&"Crawler_Idle")
	_tick(15)
	_check(_player.current_animation_position > 0.2, "Idle froze when the crawler stopped")
	_crawler.set_move_speed(SwarmPill.DEFAULT_SPEED)
	_tick(10)
	_expect(&"Crawler_Forward")
	_tick(1, 1.0)
	_expect(&"Crawler_Bite")
	_check(_rider.hits == 1, "Bite did not coincide with the contact hit")
	_tick(26, 1.0)
	_expect(&"Crawler_Forward")
	_check(_rider.hits == 1, "Animation caused an extra contact hit")
	_tick(6, 1.0)
	_expect(&"Crawler_Bite")
	_check(_rider.hits == 2, "Sustained contact missed its second bite")
	_crawler.apply_stun(0.15)
	var phase := _player.current_animation_position
	_tick(4)
	_check(is_equal_approx(phase, _player.current_animation_position), "Stun did not pause the bite")
	_tick(32)
	_expect(&"Crawler_Forward")
	_crawler.repel_from_shield(_crawler.global_position + Vector3.BACK)
	phase = _player.current_animation_position
	_tick(4)
	_check(is_equal_approx(phase, _player.current_animation_position), "Feet kept running during repel")
	_tick(35)
	_expect(&"Crawler_Forward")
	await process_frame
	if not _failed:
		print("Crawler motion verification passed.")
	quit(1 if _failed else 0)


func _verify_gait() -> void:
	var run := _player.get_animation(&"Crawler_Forward")
	var idle := _player.get_animation(&"Crawler_Idle")
	var bite := _player.get_animation(&"Crawler_Bite")
	_check(run.loop_mode == Animation.LOOP_LINEAR and idle.loop_mode == Animation.LOOP_LINEAR,
		"Locomotion and idle must loop")
	_check(bite.loop_mode == Animation.LOOP_NONE and bite.length < SwarmPill.DAMAGE_INTERVAL_SEC,
		"Bite should finish before the next contact hit")
	var rig := _crawler.get_node("Visual/Model/Crawler_Skeleton/Skeleton3D") as Skeleton3D
	var stride := run.length / 4.0
	for leg in ["Front", "Mid", "Back"]:
		var offset := 0.038 if leg == "Mid" else (-0.047 if leg == "Back" else 0.0)
		for side in ["L", "R"]:
			var foot := "%sArmIK.%s" % [leg, side]
			var path := NodePath("Crawler_Skeleton/Skeleton3D:" + foot)
			var track := run.find_track(path, Animation.TYPE_POSITION_3D)
			var opposite: bool = (side == "R") != (leg == "Mid")
			var start := stride * (offset + (0.5 if opposite else 0.0))
			var a := _crawler.to_local(rig.to_global(run.position_track_interpolate(track, start + 0.06)))
			var b := _crawler.to_local(rig.to_global(run.position_track_interpolate(track, start + 0.16)))
			var travel := Vector3.FORWARD * (0.10 * SwarmPill.DEFAULT_SPEED)
			_check(a.distance_to(b + travel) < 0.01, "%s slipped during support" % foot)
			var lift := _crawler.to_local(rig.to_global(run.position_track_interpolate(track, start + 0.30)))
			_check(a.y < 0.025 and lift.y > 0.25, "%s failed to press into or clear the sand" % foot)
	for side in ["L", "R"]:
		var path := NodePath("Crawler_Skeleton/Skeleton3D:Fang5.%s.001" % side)
		var track := bite.find_track(path, Animation.TYPE_POSITION_3D)
		var open := bite.position_track_interpolate(track, 0.05)
		var closed := bite.position_track_interpolate(track, 0.16)
		_check(open.distance_to(closed) > 0.75, "Bite lost its %s mandible motion" % side)


func _tick(frames: int, distance := 16.0) -> void:
	for i in frames:
		_rider.global_position = _crawler.global_position + Vector3.FORWARD * distance
		_crawler._physics_process(DT)
		_player.advance(DT)


func _dust_count() -> int:
	var count := 0
	for node in root.get_children():
		if node is SandImpactDust:
			count += 1
	return count


func _expect(clip: StringName, rate := 1.0) -> void:
	_check(_player.current_animation == clip and is_equal_approx(_player.speed_scale, rate),
		"Expected %s at %s, got %s at %s" % [clip, rate, _player.current_animation, _player.speed_scale])


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
