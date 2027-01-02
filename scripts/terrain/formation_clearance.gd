extends RefCounted

## The rideable height grid excludes the cliff faces, caps and freestanding
## rocks. Sweep down from above them, since a body completely inside a hollow
## triangle mesh won't register a static overlap.
const PROBE_HEIGHT := 160.0
const TERRAIN_LAYER := 1
# A formation belongs to the tile containing its anchor. Broad wall
# shoulders can project well beyond that tile into the next one.
const FORMATION_REACH_M := 96.0
var _region: TerrainManager
var _ground := _probe(0.9)
var _flight := _probe(1.0)
var _travel := _probe(1.0)


func _init(region: TerrainManager) -> void:
	_region = region


static func _probe(radius: float) -> PhysicsShapeQueryParameters3D:
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.collision_mask = TERRAIN_LAYER
	query.motion = Vector3.DOWN * PROBE_HEIGHT
	return query


func ready_at(world: Vector3) -> bool:
	var key := _region._world_to_chunk(world - _region.global_position)
	var chunk: Node3D = _region._active_chunks.get(key)
	return chunk != null and not chunk.get_meta("collision_pending", true)


static func flight_ready(terrain: TerrainManager, start: Vector3, finish: Vector3, radius: float) -> bool:
	# Resolve each owning column through the campaign. The adjoining biome
	# might have a different local origin, or no rock tiles at all.
	var pad := Vector3(1, 0, 1) * (FORMATION_REACH_M + radius)
	var first := terrain._world_to_chunk(start.min(finish) - pad)
	var last := terrain._world_to_chunk(start.max(finish) + pad)
	for col in range(first.x, last.x + 1):
		var x := (col + 0.5) * TerrainManager.CHUNK_SIZE
		var field := terrain.formation_clearance_at(x)
		if field:
			for row in range(first.y, last.y + 1):
				if not field.ready_at(Vector3(x, 0, (row + 0.5) * TerrainManager.CHUNK_SIZE)):
					return false
	return true


func flight_clear(start: Vector3, finish: Vector3, radius: float) -> bool:
	var sphere := _travel.shape as SphereShape3D
	if not is_equal_approx(sphere.radius, radius):
		sphere.radius = radius
	_travel.transform = Transform3D(Basis.IDENTITY, start)
	_travel.motion = finish - start
	var space := _region.get_world_3d().direct_space_state
	if start == finish:
		return space.intersect_shape(_travel, 1).is_empty()
	return space.cast_motion(_travel)[0] >= 1.0


func open_ground(foot: Vector3) -> bool:
	# Allow a little unevenness under the feet on otherwise open slopes.
	return ready_at(foot) and _sweep(_ground, foot + Vector3.UP * 1.15) == 0.0


func flight_surface(foot: Vector3, radius: float) -> float:
	var sphere := _flight.shape as SphereShape3D
	if not is_equal_approx(sphere.radius, radius):
		sphere.radius = radius
	return foot.y + _sweep(_flight, foot + Vector3.UP * radius)


func _sweep(probe: PhysicsShapeQueryParameters3D, end: Vector3) -> float:
	probe.transform = Transform3D(Basis.IDENTITY, end - probe.motion)
	var travel := _region.get_world_3d().direct_space_state.cast_motion(probe)
	return (1.0 - travel[0]) * PROBE_HEIGHT
