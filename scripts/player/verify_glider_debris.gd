extends SceneTree

## Run with --headless --fixed-fps 60 --script res://scripts/player/verify_glider_debris.gd
const GLIDER := preload("res://scenes/player/glider.tscn")
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _piece(at: Vector3, speed: Vector3, offset := Vector3.ZERO) -> RigidBody3D:
	var piece := DebrisBudget.create_body()
	piece.gravity_scale = 0.0
	piece.continuous_cd = true
	piece.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	var shape := CollisionShape3D.new()
	shape.shape = SphereShape3D.new()
	shape.shape.radius = 0.16
	shape.position = offset
	piece.add_child(shape)
	piece.position = at - offset
	piece.linear_velocity = speed
	root.add_child(piece)
	return piece


func _run() -> void:
	# Use the real board with the Badlands terrain mask. Without input or
	# hover forces a single obstructed CCD step shows up in travel distance.
	var board := GLIDER.instantiate() as GliderPlayer
	board.get_node("HoverboardAudio").free()
	board.set_collision_mask_value(1, true)
	board.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	board.linear_velocity = Vector3.BACK * 35.0
	root.add_child(board)
	var nose := _piece(Vector3(0, 0.08, 4), Vector3.FORWARD * 12.0)
	# A limb can be centred on the rider while its original pivot misses.
	var chest := _piece(Vector3(0, 1.2, 4), Vector3.FORWARD * 12.0, Vector3.LEFT * 1.6)
	var miss := _piece(Vector3(3, 0.08, 4), Vector3.FORWARD * 12.0)
	var ground := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(floor_shape)
	ground.position.y = -3.0
	root.add_child(ground)
	var falling := _piece(Vector3(5, -2, 0), Vector3.DOWN * 12.0)
	await physics_frame
	var start := board.global_position
	var speed := board.linear_velocity
	var contacts := 0
	for tick in 18:
		await physics_frame
		contacts += board.get_contact_count()
	var travel := board.global_position - start
	var expected := speed * (18.0 / Engine.physics_ticks_per_second)
	_check(contacts == 0, "Debris registered a solid board contact")
	_check(board.linear_velocity.is_equal_approx(speed), "Debris changed board velocity")
	_check(travel.distance_to(expected) < 0.001, "A fragment interrupted glider travel")
	_check(nose.linear_velocity.z > speed.z, "Deck hit did not bounce away")
	_check(chest.linear_velocity.z > speed.z, "Rider hit did not bounce away")
	_check(absf(chest.linear_velocity.x) < 0.01, "The model pivot skewed the rebound")
	_check(miss.linear_velocity.z == -12.0, "A passing piece was deflected")
	_check(falling.position.y > -3.0 and falling.linear_velocity.y > -1.0, "Debris fell through terrain")
	print("Glider travel ", travel, " expected ", expected, " contacts ", contacts,
			" deck ", nose.linear_velocity, " rider ", chest.linear_velocity)
	board.linear_velocity = Vector3.RIGHT * GliderPhysics.BOOST_ABSOLUTE_MAX
	var fast := _piece(board.position + Vector3(7.5, 1.1, 0), Vector3.LEFT * 12.0)
	for tick in 8:
		await physics_frame
	_check(is_equal_approx(board.linear_velocity.x, GliderPhysics.BOOST_ABSOLUTE_MAX),
			"Debris slowed a boosted slide")
	_check(fast.linear_velocity.x > board.linear_velocity.x, "Boost skipped a fragment")
	fast.queue_free()
	for node in [board, nose, chest, miss, falling, ground]:
		node.queue_free()
	await process_frame
	if not _failed:
		print("Glider debris deflection verified.")
	quit(1 if _failed else 0)
