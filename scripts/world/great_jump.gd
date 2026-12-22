extends StaticBody3D

# A temporary patch of sand rising through the original terrain. Move the mesh,
# collision and rider's sampled surface together, without touching streamed chunks.
const APPROACH := 400.0
const LENGTH := 282.0
const BACK := 33.0
const GRID := 106
const STEP_X := 3.0
const STEP_Z := 2.0
const HALF_WIDTH := 105.0
# Measure along the westbound course. Lateral separation is not landing room.
const MIN_RECOVERY_DISTANCE := 2500.0
const Wind := preload("res://scripts/vfx/wind_tunnel.gd")


class RampWind extends Wind:
	func radius_at(distance: float) -> float:
		return lerpf(24.0, 11.0, smoothstep(0.0, LENGTH, distance))


var rise := 32.0
var wind: RampWind
var heights := PackedFloat32Array()
var age := 0.0
var sinking := -1.0
var spent := false
var rider: GliderPlayer
var terrain: TerrainManager


static func has_clearance(director: EonDirector, ring_x: float) -> bool:
	if director == null or not director.is_rescuing_eon():
		return false
	var eon := director.get_eon_position()
	return eon != Vector3.ZERO and ring_x - eon.x > MIN_RECOVERY_DISTANCE


func setup(manager: TerrainManager, player: GliderPlayer, entrance: Vector3) -> void:
	terrain = manager
	rider = player
	# Local x runs from zero at the lip back to LENGTH at the wide entrance.
	global_position = Vector3(entrance.x - LENGTH, 0.0, entrance.z)
	# Span valleys with one continuous incline instead of copying dune crests
	# into the launch lane. Blend back to the desert along both shoulders.
	var foot := terrain.sample_height(entrance.x, entrance.z)
	var lip := maxf(foot, terrain.sample_height(global_position.x, entrance.z)) + 28.0
	for n in range(0, int(LENGTH) + 1, 6):
		var t := 1.0 - n / LENGTH
		if t < 0.35:
			continue
		for side in [-16.0, 0.0, 16.0]:
			var ground := terrain.sample_height(global_position.x + n, entrance.z + side)
			lip = maxf(lip, foot + (ground + 1.0 - foot) / t)
	var vertices := PackedVector3Array()
	for row in GRID:
		for col in GRID:
			var x := col * STEP_X - BACK
			var z := row * STEP_Z - HALF_WIDTH
			var base := terrain.sample_height(global_position.x + x, global_position.z + z)
			var climb := clampf(1.0 - x / LENGTH, 0.0, 1.0)
			var width := 1.0 - smoothstep(_lane(x), lerpf(HALF_WIDTH, 64.0, climb), absf(z))
			var back := 1.0 - smoothstep(0.0, BACK, -x)
			var deck := lerpf(foot, lip, climb)
			var entry := smoothstep(0.0, 0.13, climb)
			var height := lerpf(base - 1.5, deck, entry * width * back)
			rise = maxf(rise, height - base + 3.0)
			vertices.append(Vector3(x, height, z))
			heights.append(height)
	position.y = -rise
	var indices := ChunkBuilder._build_indices(GRID)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_NORMAL] = ChunkBuilder._compute_normals_from_indices(vertices, indices)
	var sand := MeshInstance3D.new()
	var surface := ArrayMesh.new()
	surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	sand.mesh = surface
	sand.material_override = terrain.sand_material
	add_child(sand)
	var collider := CollisionShape3D.new()
	collider.shape = surface.create_trimesh_shape()
	add_child(collider)
	terrain.jump_dune = self


func _lane(x: float) -> float:
	return lerpf(18.0, 36.0, clampf(x / LENGTH, 0.0, 1.0))


func _start_wind() -> void:
	var lip := Vector2(global_position.x, global_position.z)
	var route := Wind.Route.new(lip + Vector2.RIGHT * LENGTH, lip)
	route.size_multiplier = 3.0
	wind = RampWind.new()
	add_child(wind)
	wind.build(terrain, route)


# Interpolate the same two triangles per cell used by the physics mesh.
func _surface(x: float, z: float) -> float:
	var u := (x + BACK) / STEP_X
	var v := (z + HALF_WIDTH) / STEP_Z
	var i := floori(u) + floori(v) * GRID
	u -= floorf(u)
	v -= floorf(v)
	if u + v <= 1.0:
		return heights[i] * (1.0 - u - v) + heights[i + 1] * u + heights[i + GRID] * v
	return heights[i + GRID + 1] * (u + v - 1.0) + heights[i + GRID] * (1.0 - u) + heights[i + 1] * (1.0 - v)


func height_at(x: float, z: float) -> float:
	x -= global_position.x
	z -= global_position.z
	if x <= -BACK or x >= LENGTH or absf(z) >= HALF_WIDTH:
		return -INF
	return global_position.y + _surface(x, z)


func _physics_process(delta: float) -> void:
	age += delta
	var p := rider.global_position - global_position
	if sinking >= 0.0:
		sinking += delta
		position.y = -rise * smoothstep(0.0, 1.6, sinking)
		if sinking >= 1.6:
			queue_free()
		return
	position.y = -rise * (1.0 - smoothstep(0.35, 1.55, age))
	var passed := p.x < -55 or absf(p.z) > 200 or p.x > LENGTH + APPROACH + 120
	var abandoned := age > 30.0 and (p.x < -BACK or p.x > LENGTH or absf(p.z) > HALF_WIDTH)
	var director := get_tree().get_first_node_in_group("eon_director") as EonDirector
	var ring_x := global_position.x + LENGTH + APPROACH
	if rider.is_run_ended() or abandoned or (age > 1.6 and passed) or not has_clearance(director, ring_x):
		if wind != null:
			wind.queue_free()
		sinking = 0.0
		return
	if age >= 1.55 and wind == null:
		_start_wind()
	if spent or age < 1.55 or rider.freeze or not rider.is_piloted() or rider.is_braking():
		return
	if absf(p.z) > _lane(p.x) or p.x >= LENGTH or p.x < -2.0 or rider.velocity.x >= -1.0:
		return
	var altitude := p.y - _surface(p.x, p.z)
	if altitude > 8.0 or altitude < -2.0:
		return
	if p.x <= 3.0:
		spent = true
		var recovering := director != null and director.is_rescuing_eon()
		rider.launch_great_jump(director.get_eon_position().x if recovering else -INF)
	elif rider.is_grounded() and rider.is_forward_held():
		rider.assist_jump_climb()


func _exit_tree() -> void:
	if is_instance_valid(terrain) and terrain.jump_dune == self:
		terrain.jump_dune = null
