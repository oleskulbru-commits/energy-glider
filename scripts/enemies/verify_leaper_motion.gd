extends SceneTree

## Run with --headless --fixed-fps 60 --script res://scripts/enemies/verify_leaper_motion.gd
const LEAPER := preload("res://scenes/enemies/leaper_pill.tscn")
const STEP := 1.0 / 60.0
const TIPS := {
	"toe.L": "foot.L", "toe.R": "foot.R",
	"hand.L.003": "hand.L.002", "hand.R.003": "hand.R.002",
}

var _failed := false
var _pill: LeaperPill
var _rig: Skeleton3D
var _target := Node3D.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	root.add_child(_target)
	for span in [LeaperPill.LEAP_RANGE_MIN_M, LeaperPill.LEAP_RANGE_M, LeaperPill.LEAP_RANGE_MAX_M]:
		await _verify_pounce(span)
	for state in [&"stop_run", &"jump", &"air"]:
		await _verify_interruption(state)
	if not _failed:
		print("Leaper motion verification passed.")
	quit(1 if _failed else 0)


func _bone(bone: StringName) -> Vector3:
	var pose := _rig.get_bone_global_pose(_rig.find_bone(bone))
	return _pill.to_local(_rig.to_global(pose.origin))


func _check_tips() -> void:
	for name: String in TIPS:
		var tip := _rig.find_bone(name)
		var limb := _rig.find_bone(TIPS[name])
		var bind := _rig.get_bone_global_rest(limb).affine_inverse() * _rig.get_bone_global_rest(tip)
		var expected := _rig.get_bone_global_pose(limb) * bind
		var actual := _rig.get_bone_global_pose(tip)
		_check(actual.origin.distance_to(expected.origin) < 0.001, "%s separated during a blend" % name)


func _spawn(span: float, approach: float) -> AnimationNodeStateMachinePlayback:
	# A real moving pursuit on a level plane. Practice disables player damage.
	_target.position = Vector3.FORWARD * (span + approach)
	_pill = LEAPER.instantiate()
	root.add_child(_pill)
	_pill.enable_practice_lane()
	_pill.configure(null, _target)
	_pill._jump_range_m = span
	_pill._leap_sec = LeaperPill.leap_sec_for_range(span)
	_rig = _pill.get_node("Visual/Model/Leaper_Rig/Skeleton3D")
	var tree := _pill.get_node("Visual/AnimationTree") as AnimationTree
	return tree.get("parameters/playback") as AnimationNodeStateMachinePlayback


func _verify_interruption(state: StringName) -> void:
	var playback := _spawn(LeaperPill.LEAP_RANGE_M, 0.0)
	for frame in 240:
		await physics_frame
		if playback.get_current_node() == state and playback.get_current_play_position() > 0.2:
			break
	_check(playback.get_current_node() == state, "Failed to reach %s" % state)
	if state == &"stop_run":
		var phase := playback.get_current_play_position()
		_pill.apply_stun(0.3)
		for frame in 12:
			await physics_frame
		_check(is_equal_approx(phase, playback.get_current_play_position()), "Windup ran during stun")
		for frame in 14:
			await physics_frame
		_check(playback.get_current_play_position() > phase, "Windup did not resume")
	_pill.repel_from_shield(_pill.position + Vector3.FORWARD)
	for tick in 70:
		await physics_frame
		if tick == 4:
			_check(playback.get_current_node() == &"land", "Shield failed to interrupt %s" % state)
	_check(playback.get_current_node() == &"run", "Shield left the Leaper stuck in %s" % state)
	_pill.free()


func _verify_pounce(span: float) -> void:
	# Enter braking on a different stride phase for each jump distance.
	var playback := _spawn(span, 13.75 + (span - LeaperPill.LEAP_RANGE_M) * 0.04)
	var start := -1
	var launch := -1
	var land := -1
	var planted := [0, 0]
	var previous: Array[Vector3] = []
	var loaded := false
	var kick := false
	var tucked := false
	var braced := false
	var absorbed := false
	var resumed := false
	for frame in 480:
		await physics_frame
		var state := playback.get_current_node()
		var left := _bone(&"toe.L")
		var right := _bone(&"toe.R")
		var hip := _bone(&"spine")
		if playback.get_fading_from_node() != &"":
			_check_tips()
		if frame == 0:
			_check(_bone(&"spine.004").y < -0.3, "The Leaper should begin buried")
		if state == &"run" and start < 0 and playback.get_fading_from_node() == &"":
			var feet := [_pill.to_global(left), _pill.to_global(right)]
			for i in previous.size():
				var phase := playback.get_current_play_position() - 0.25 * i
				var toe := left if i == 0 else right
				if phase >= 2 * STEP and phase <= 8 * STEP:
					_check(toe.y < -0.02 and toe.y > -0.09, "Running toes should dig into sand")
					_check(feet[i].distance_to(previous[i]) < 0.015, "A planted toe slid during pursuit")
					planted[i] += 1
			previous.assign(feet)
		elif state == &"stop_run":
			if start < 0:
				start = frame
			loaded = loaded or (hip.y < 0.4 and maxf(left.y, right.y) < 0.0)
		if _pill.leap_state == LeaperPill.LeapState.LEAP:
			if launch < 0:
				launch = frame
			kick = kick or (_pill._leap_t < 0.25 and minf(left.z, right.z) > 0.65)
			tucked = tucked or (absf(_pill._leap_t - 0.5) < 0.04 and minf(left.y, right.y) > 0.47)
			braced = braced or (_pill._leap_t > 0.96 and maxf(left.y, right.y) < 0.05)
		elif _pill.leap_state == LeaperPill.LeapState.RECOVER:
			if land < 0:
				land = frame
			absorbed = absorbed or (hip.y < 0.46 and maxf(left.y, right.y) < -0.07)
			_check(state != &"run" and maxf(left.y, right.y) < 0.05, "Feet lifted before recovery ended")
		elif land >= 0 and state == &"run":
			resumed = true
			break
	_check(planted.min() >= 5 and loaded, "Missing alternating support or pre-launch crouch")
	_check(absf((launch - start) * STEP - LeaperPill.CHARGE_SEC) <= 2 * STEP, "Charge duration changed")
	_check(absf((land - launch) * STEP - _pill._leap_sec) <= 2 * STEP, "Air duration changed")
	_check(kick and tucked and braced, "Missing kick, tuck or landing reach at %s m" % span)
	_check(absorbed and resumed, "Expected impact compression followed by pursuit")
	_pill.free()


func _check(ok: bool, message: String) -> void:
	if not ok and not _failed:
		_failed = true
		push_error(message)
