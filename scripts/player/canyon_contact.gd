extends RefCounted

## The board still uses continuous rigid body collision. Resolve the strongest
## obstruction once, even on a seam between the terrain and a rock shell.
const FLOOR_Y := 0.70
const HIT_SPEED := 5.0
const SCRAPE_SPEED := 3.0
const REARM_SEC := 0.18

var _cooldown := 0.0
var _original_material: PhysicsMaterial
var rider: CollisionShape3D
var _probe := PhysicsRayQueryParameters3D.new()
var top := Vector3.INF
var top_normal := Vector3.UP
var left_top := false


func enter(board: GliderPlayer) -> void:
	# Meter losses here. Solver friction otherwise grabs the board on a brush.
	_original_material = board.physics_material_override
	var skid := PhysicsMaterial.new()
	skid.friction = 0.0
	board.physics_material_override = skid
	if not rider:
		# Protect the rider below a low roof, leaving the mast and sail free.
		var capsule := CapsuleShape3D.new()
		capsule.radius = 0.28
		capsule.height = 1.65
		rider = CollisionShape3D.new()
		rider.name = "RiderClearance"
		rider.shape = capsule
		rider.position.y = 1.0
		board.add_child(rider)
	rider.disabled = false
	_probe.collision_mask = 1


func leave(board: GliderPlayer) -> void:
	board.physics_material_override = _original_material
	rider.disabled = true


func reset() -> void:
	_cooldown = 0.0
	top = Vector3.INF
	left_top = false


func sample_top(board: GliderPlayer, bed: float, on_bridge: bool) -> void:
	# Only probe while descending above the bed or already on a raised
	# rock. A single supporting plane keeps the nose steady across a lip.
	var riding := top != Vector3.INF
	top = Vector3.INF
	var p := board.global_position
	left_top = riding and not on_bridge and p.y - bed > GliderPhysics.HOVER_ZONE
	if on_bridge or (not riding and (not board.is_gliding() or board.velocity.y > 0.0)):
		return
	_probe.from = p + Vector3.UP * 0.15
	_probe.to = p + Vector3.DOWN * 1.4
	var hit := board.get_world_3d().direct_space_state.intersect_ray(_probe)
	if hit.is_empty() or hit.normal.y < FLOOR_Y or hit.position.y <= bed + 0.15:
		return
	if hit.collider.is_in_group(&"canyon_solid"):
		top = hit.position
		top_normal = hit.normal
		left_top = false


func top_height(x: float, z: float) -> float:
	return top.y - ((x - top.x) * top_normal.x + (z - top.z) * top_normal.z) / top_normal.y


func resolve(board: GliderPlayer, state: PhysicsDirectBodyState3D) -> void:
	_cooldown = maxf(0.0, _cooldown - state.step)
	var best := -1
	var closing := -0.5
	var steel := false
	for i in state.get_contact_count():
		var normal := state.get_contact_local_normal(i)
		if normal.y >= FLOOR_Y:
			continue
		var body := state.get_contact_collider_object(i) as StaticBody3D
		if not body:
			continue
		var tower := body.is_in_group(&"tower_structure")
		if not tower and not body.is_in_group(&"canyon_solid"):
			continue
		var speed := -state.get_contact_local_velocity_at_position(i).dot(normal)
		if speed > closing:
			best = i
			closing = speed
			steel = tower
	if best < 0:
		return

	var surface := state.get_contact_local_normal(best)
	var incoming := state.get_contact_local_velocity_at_position(best)
	var ceiling := surface.y <= -FLOOR_Y
	# Stone steps are walls at riding height. Never trade forward speed for
	# vertical speed on their sloping normals, or kick up off a low roof.
	var normal := Vector3.DOWN if ceiling else Vector3(surface.x, 0, surface.z).normalized()
	var hit := closing >= HIT_SPEED and _cooldown <= 0.0
	var v := state.linear_velocity
	var along := v.slide(normal)
	if not ceiling:
		along.y = minf(v.y, maxf(0.0, incoming.y))
	if hit:
		_cooldown = REARM_SEC
		# A shallow brush loses almost no pace. A direct crash has little
		# tangent left and gets a short, bounded push clear of the face.
		var angle := closing / maxf(incoming.length(), 0.001)
		var loss := 0.32 * smoothstep(0.1, 0.95, angle) * smoothstep(HIT_SPEED, 28.0, closing)
		along.x *= 1.0 - loss
		along.z *= 1.0 - loss
	var rebound := minf(closing * 0.13, 3.5) if hit else 0.0
	state.linear_velocity = along + normal * maxf(v.dot(normal), rebound)
	var slip := Vector3(along.x, 0, along.z)
	if hit or slip.length_squared() > SCRAPE_SPEED * SCRAPE_SPEED:
		board.wall_contact.emit(state.get_contact_collider_position(best), surface,
				closing if hit else 0.0, slip, steel)
