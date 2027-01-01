extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/player/verify_glider_camera.gd
const RigScene := preload("res://scenes/player/player_rig.tscn")
const Pellet := preload("res://scenes/weapons/shotgun_pellet.tscn")
const DT := 1.0 / 60.0
const CRUISE := GliderPhysics.FLAT_MAX_SPEED
var rig := RigScene.instantiate() as PlayerRig
var board: GliderPlayer
var cam: GliderCamera
var failed := false


class Floor extends TerrainManager:
	var probes := 0
	var landscape := Vector3.ZERO
	var samples := 0
	var gap := false

	func _ready() -> void:
		stream_chunks = false

	func camera_landscape(_point: Vector3) -> Vector3:
		samples += 1
		return landscape

	func sample_height(_x: float, z: float) -> float:
		probes += 1
		return -200.0 if gap and z >= 3.0 else 0.0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _run() -> void:
	GameSettings.preferences.merge({"shake": true, "reduced": false, "fov": 78.0}, true)
	for child in rig.get_children():
		if child.name not in [&"Glider", &"GliderInput", &"PlayerHealth", &"PlayerDamageFeedback"]:
			child.free()
	rig.get_node("Glider/HoverboardAudio").free()
	root.add_child(rig)
	board = rig.get_glider()
	cam = rig.get_follow_camera()
	# Isolate the actual boom and roll from the existing handheld noise.
	cam.handheld_rot_amplitude_deg = 0.0
	cam.impact_rot_amplitude_deg = 0.0
	var start := board.global_transform
	var velocity := board.velocity
	_check_drive()
	_check_turn_and_aim()
	_check_air()
	_check_impacts()
	_check_framing()
	_check_preferences()
	_check(board.global_transform == start and board.velocity == velocity, "Camera moved the board")
	rig.free()
	if not failed:
		print("Glider camera verification passed.")
	quit(int(failed))


func _arm() -> Vector3:
	return cam.global_position - board.global_position - Vector3.UP * cam.pivot_height


func _ride(ticks: int, speed := CRUISE, up := 0.0, grounded := true) -> Vector3:
	for i in ticks:
		cam.follow(board, 0.0, Vector3(0, up, speed), DT, grounded, null)
	return _arm()


func _reset() -> Vector3:
	cam.reset_follow_state()
	cam.request_hard_snap()
	return _ride(1)


func _check_drive() -> void:
	var rest := _reset()
	_check(absf(rest.length() - 6.0) < 0.001 and is_equal_approx(cam.fov, 82.0), "Cruise framing")
	for i in 18:
		_ride(1, CRUISE + 0.22 * i)
	_check(_arm().length() > 6.08, "Missing acceleration lag")
	for i in 18:
		_ride(1, CRUISE + 3.74 - 0.40 * i)
	_check(_arm().length() < 5.89, "Braking did not close the gap")
	_reset()
	var floor := Floor.new()
	root.add_child(floor)
	var v := Vector3.BACK * CRUISE
	cam.follow(board, 0.0, v, DT, true, floor)
	var budget := floor.probes
	Input.action_press("boost")
	_ride(4)
	_check(cam.fov > 82.0 and cam.fov < 85.0 and _arm().length() > 6.24, "Missing boost onset")
	for i in 100:
		floor.probes = 0
		cam.follow(board, 0.0, v, DT, true, floor)
		_check(floor.probes == budget, "Extra terrain probes under boost")
	_check(absf(_arm().length() - 6.6) < 0.01 and absf(cam.fov - 88.0) < 0.01, "Boost framing")
	_check(absf(_arm().y - rest.y + 0.15) < 0.001, "Boost height")
	Input.action_release("boost")
	_check(_ride(100).distance_to(rest) < 0.001, "Boost left a permanent zoom offset")
	floor.free()


func _check_turn_and_aim() -> void:
	_reset()
	for i in 26:
		cam.follow(board, -i * GliderPlayer.SAIL_TURN_RATE * DT, Vector3.BACK * CRUISE, DT, true, null, true)
	_check(_arm().x > 0.17 and cam.global_basis.y.x < 0.0, "Right carve should swing left and lean right")
	_check(absf(rad_to_deg(cam._motion.bank) - 1.5) < 0.1, "Cruise roll limit")
	cam.set_orbit_hold(true)
	cam.apply_look_input(88, -16)
	var heading := cam.get_forward_flat()
	var look := cam.get_look_offset(0.0)
	for i in 50:
		cam.follow(board, i * DT, Vector3.BACK * CRUISE, DT, true, null, true)
	cam.add_impact_trauma(1.0, Vector3.RIGHT)
	_ride(4)
	var optical := MathUtil.horizontal(-cam.global_basis.z).normalized()
	_check(heading == cam.get_forward_flat() and look == cam.get_look_offset(0.0), "Aim or orbit drifted")
	_check(optical.distance_to(heading) < 0.0001 and absf(cam._motion.bank) < 0.0001, "Unstable aim")
	cam.set_orbit_hold(false)


func _check_air() -> void:
	var rest := _reset()
	var launch := _ride(5, CRUISE, 4.0, false)
	_check(launch.y < rest.y - 0.06 and launch.z < rest.z, "Takeoff lag")
	_ride(16, CRUISE, 0.0, false)
	_check(_arm().length() > 6.15 and cam._motion.handheld_scale < 0.4, "Quiet, wider apex")
	_check(_ride(30, CRUISE, -10.0, false).y > rest.y + 1.0, "Landing area hidden")
	_ride(210)
	_check(_arm().distance_to(rest) < 0.01, "Descent framing failed to settle")
	board.landed.emit(2.0)
	_check(absf(_ride(3).y - rest.y) < 0.01, "Soft touchdown bumped the camera")
	board.landed.emit(14.0)
	_check(_ride(3).y < rest.y - 0.09, "Heavy touchdown missing compression")
	_check(_ride(60).distance_to(rest) < 0.001, "Landing kick persisted")


func _check_impacts() -> void:
	var rest := _reset()
	cam.wall_contact(Vector3.LEFT, 36.0, Vector3.ZERO)
	_check(_ride(3).x < -0.08, "Wall kick direction")
	_reset()
	cam.wall_contact(Vector3.RIGHT, 0.0, Vector3.BACK * 24.0)
	_check(_ride(1).x > 0.0 and _ride(3).x < 0.0, "No vibration along scrape normal")
	_check(_ride(10).distance_to(rest) < 0.001, "Scrape persisted")
	CameraImpactShake.request(self, board.global_position + Vector3.LEFT * 60.0, 1.0, 20.0, true)
	_check(_ride(3).distance_to(rest) < 0.001, "Distant explosion moved the camera")
	for i in 16:
		CameraImpactShake.request(self, board.global_position + Vector3.LEFT, 1.0, 20.0, true)
	var push := _ride(3).x
	_check(push > 0.10 and push < 0.14, "Blast direction or chain impulse limit")
	_reset()
	(rig.get_node("PlayerHealth") as PlayerHealth).take_damage(2, Vector3.LEFT)
	_check(_ride(3).x < -0.02, "Accepted hit lost its direction")
	_reset()
	var shot := Pellet.instantiate() as ShotgunPellet
	rig.add_child(shot)
	shot.launch(Vector3.ZERO, Vector3.BACK, Vector3.ZERO, PackedVector3Array([Vector3.FORWARD]), 80, 30)
	_check(_ride(3).z < rest.z - 0.02, "Shotgun recoil should move away from the muzzle")
	_check(_reset().is_equal_approx(rest) and cam.get_impact_trauma() == 0.0, "Kick leaked across a snap")


func _cross(floor: Floor, ticks: int) -> Vector3:
	for i in ticks:
		cam.follow(board, 0.0, Vector3.BACK * CRUISE, DT, true, floor)
	return _arm()


func _check_framing() -> void:
	var rest := _reset()
	var floor := Floor.new()
	root.add_child(floor)
	_cross(floor, 1)
	var budget := floor.probes
	floor.landscape = Vector3(1, 0, 0)
	var dunes := _cross(floor, 120)
	_check(dunes.y < rest.y - 0.12 and dunes.y > rest.y - 0.16, "Dune height out of range")
	_check(floor.samples <= 17, "Landscape polled too often")
	floor.landscape = Vector3(0, 1, 0)
	var first := _cross(floor, 8)
	_check(first.distance_to(dunes) < 0.10, "Abrupt change at canyon entry")
	var canyon := _cross(floor, 120)
	_check(canyon.z > rest.z + 0.30 and canyon.z < rest.z + 0.34, "Canyon framing")
	floor.landscape.y = 0.25
	_check(_cross(floor, 120).z < canyon.z - 0.20, "Canyon never opened out")
	floor.landscape = Vector3(0, 0, 1)
	_check(_cross(floor, 120).distance_to(rest) < 0.001, "Safe plate changed the view")
	floor.probes = 0
	floor.gap = true
	var lip := _cross(floor, 9)
	_check(lip.y > rest.y + 0.20 and lip.y < rest.y + 0.31, "No timely drop preview")
	_check(floor.probes == budget * 9, "Framing introduced more surface probes")
	floor.gap = false
	_check(_cross(floor, 4).y >= lip.y, "Drop preview flickered at the edge")
	_check(_cross(floor, 130).distance_to(rest) < 0.001, "Drop framing persisted")
	_check_boss_framing(floor, rest)
	floor.landscape = Vector3(0, 1, 0)
	_cross(floor, 80)
	cam.request_hard_snap()
	_check(_cross(floor, 1).distance_to(rest) < 0.001, "Framing leaked across a checkpoint")
	cam.reduced_motion = true
	_check(_cross(floor, 60).distance_to(rest) < 0.001, "Reduced motion kept auto-framing")
	cam.reduced_motion = false
	floor.free()


func _check_boss_framing(floor: Floor, rest: Vector3) -> void:
	var boss := SunEater.new()
	root.add_child(boss)
	boss.global_position = board.global_position + Vector3.FORWARD * 60.0
	_check(_cross(floor, 120).distance_to(rest) < 0.001, "Boss behind the camera")
	boss.global_position = board.global_position + Vector3.BACK * 200.0
	_check(_cross(floor, 120).distance_to(rest) < 0.001, "Distant boss changed the view")
	boss.global_position = board.global_position + Vector3.BACK * 60.0
	boss.hide()
	_check(_cross(floor, 120).distance_to(rest) < 0.001, "Hidden boss changed the view")
	boss.show()
	var wide := _cross(floor, 120)
	_check(wide.z < rest.z - 0.23 and cam.fov > 83.9 and cam.fov <= 84.0, "Boss reveal")
	_check(wide.y < rest.y - 0.12, "Lost boss headroom")
	floor.landscape = Vector3(1, 0, 0)
	_check(_cross(floor, 120).distance_to(wide) < 0.002, "Dune and boss framing stacked")
	cam.set_orbit_hold(true)
	_check(_cross(floor, 40).distance_to(rest) < 0.001 and absf(cam.fov - 82.0) < 0.001, "Boss disrupted aim")
	cam.set_orbit_hold(false)
	_cross(floor, 40)
	boss.free()
	floor.landscape = Vector3.ZERO
	_check(_cross(floor, 150).distance_to(rest) < 0.001 and absf(cam.fov - 82.0) < 0.001, "Boss exit")


func _check_preferences() -> void:
	cam.cycle_distance_preset()
	GameSettings.preferences.fov = 96
	rig.apply_preferences()
	Input.action_press("boost")
	_ride(100)
	_check(cam.fov > 105.9, "Boost ignored custom FOV")
	for reduced: bool in [true, false]:
		GameSettings.preferences.reduced = reduced
		GameSettings.preferences.shake = reduced
		rig.apply_preferences()
		cam.wall_contact(Vector3.LEFT, 40.0, Vector3.BACK * 20.0)
		cam.add_impact_trauma(1.0, Vector3.LEFT)
		board.landed.emit(14.0)
		var arm := _ride(3)
		_check(absf(arm.length() - 9.5) < 0.001 and absf(cam.fov - 100.0) < 0.01, "Motion or zoom override")
		_check(cam.get_impact_trauma() == 0.0, "Disabled impacts still active")
	Input.action_release("boost")
