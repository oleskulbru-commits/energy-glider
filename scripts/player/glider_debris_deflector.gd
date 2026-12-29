extends Area3D

## A solid contact can stop even a heavy board during continuous collision
## detection. Only change the fragment's motion, once as it enters the area.
@onready var _board := get_parent() as GliderPlayer


func _ready() -> void:
	collision_mask = DebrisBudget.DEBRIS_LAYER
	body_entered.connect(_deflect)
	_follow_board(1.0 / Engine.physics_ticks_per_second)


func _physics_process(delta: float) -> void:
	_follow_board(delta)


func _follow_board(delta: float) -> void:
	# Centre the sensor on the next step. Orient its long side along fast
	# slides so even a full boost cannot skip over a small fragment.
	var step := _board.linear_velocity * delta
	var direction := step.slide(Vector3.UP)
	var orientation := _board.global_basis
	if direction.length_squared() > 0.25:
		orientation = Basis.looking_at(direction)
	global_transform = Transform3D(orientation, _board.global_position + 1.5 * step)


func _deflect(body: Node3D) -> void:
	var piece := body as RigidBody3D
	if not piece or not _board.is_piloted() or _board.is_run_ended() or _board.freeze:
		return

	# Fractured limbs can retain an off-centre model pivot. Jolt supplies
	# the rotated centre-of-mass offset relative to that pivot.
	var state := PhysicsServer3D.body_get_direct_state(piece.get_rid())
	var center := piece.global_position
	if state:
		center += state.center_of_mass
	# Reconstruct the incoming side even if a fast fragment crossed the
	# centre of the board during the last physics step.
	var relative := piece.linear_velocity - _board.linear_velocity
	var offset := center - _board.global_position - relative * get_physics_process_delta_time()
	offset.y -= clampf(offset.y, 0.08, 1.32)
	var normal := offset.normalized()
	var closing := -relative.dot(normal)
	if closing <= 0.0:
		return

	var rebound := clampf(0.42 * closing, 2.5, 12.0)
	var lift := minf(0.22 * closing, 5.0) * (1.0 - absf(normal.y))
	piece.apply_central_impulse((normal * (closing + rebound) + Vector3.UP * lift) * piece.mass)
