extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_tower_departures.gd
## These campaigns used to put the rider over a gap or into a cliff on a
## straight departure. Use the transition preview to stream the real colliders.
const Review := preload("res://scripts/test/biome_transitions_test.gd")
const Terrain := Review.Preview.Terrain
const CLEAR_M := 200
var review: Review
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _run() -> void:
	review = preload("res://scenes/test/biome_transitions_test.tscn").instantiate()
	root.add_child(review)
	current_scene = review
	await process_frame
	await _drive(8, 4, Terrain.Biome.FRACTURED_WASTELAND)
	await _drive(1100, 11, Terrain.Biome.BADLANDS)
	paused = false
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	_check(await audio.unload_scene(self), "Audio survived scene teardown")
	if not failed:
		print("Campaign tower departures passed.")
	quit(int(failed))


func _drive(value: int, number: int, biome: int) -> void:
	var label := "Seed %d, Tower %d" % [value, number]
	if not await review._load_world(value):
		_check(false, label + " did not load")
		return
	paused = false
	var preview := review._preview
	var ground := preview.ground
	var west := ground.plan.tower_distances[number - 1]
	_check(ground.plan.for_tower(number).biome == biome, label + " no longer covers the intended biome")
	await preview.skip_to(0, ground.transitions[0] - west + 35.0)
	await physics_frame
	await physics_frame
	var tower: UpgradeTower
	for candidate: UpgradeTower in get_nodes_in_group("upgrade_tower"):
		if candidate.tower_index == number:
			tower = candidate
			break
	if not tower or ground.spawn_progress() < 1.0:
		_check(false, label + " missing tower or colliders")
		return
	var exit := PlayerRig.in_front_xz(tower.global_position)
	for z in [exit.y - 12.0, exit.y, exit.y + 12.0]:
		var height := ground.sample_height(exit.x, z)
		for distance in range(1, CLEAR_M + 1):
			var next := ground.sample_height(exit.x - distance, z)
			if absf(next - height) > 0.35:
				_check(false, "%s unsafe grade %d m after exit at z=%.1f" % [label, distance, z])
				break
			height = next

	var board := preview.rig.get_glider()
	board.velocity = Vector3.LEFT * 60.0
	preview.rig.teleport_in_front_of(tower.global_position)
	_check(is_equal_approx(board.get_horizontal_speed(), 60.0), label + " lost approach speed")
	Input.action_press("move_forward")
	for tick in 600:
		await physics_frame
		if board.is_run_ended() or board.global_position.x <= exit.x - CLEAR_M:
			break
	Input.action_release("move_forward")
	var travel := exit.x - board.global_position.x
	_check(not board.is_run_ended() and travel >= CLEAR_M and board.velocity.x < -15.0,
			"%s stopped or fell after %.1f m" % [label, travel])
	print("%s drove %.1f m straight ahead" % [label, travel])
