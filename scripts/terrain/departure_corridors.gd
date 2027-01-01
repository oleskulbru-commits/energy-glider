extends RefCounted

## World-space strips shared by placement, the glider, and terrain workers.
## Build once before streaming. Most strips only exclude obstructions.
const Route := preload("res://scripts/game/biome_route.gd")
const LENGTH := Route.TOWER_DEPARTURE_M
const HALF_WIDTH := 22.0
const BLEND := 45.0
const COLUMN := ChunkBuilder.CHUNK_SIZE

class Lane:
	var site: Vector2
	var direction: Vector2
	var profile := PackedFloat32Array()

	func _init(pos: Vector2, facing := Vector2.LEFT) -> void:
		site = pos
		direction = facing

	func distance_to(p: Vector2) -> float:
		var offset := p - site
		return (offset - direction * clampf(offset.dot(direction), 0.0, LENGTH)).length()

	func grade(p: Vector2, height: float) -> float:
		var d := distance_to(p)
		if d >= HALF_WIDTH + BLEND:
			return height
		var t := clampf((p - site).dot(direction) / LENGTH, 0.0, 1.0) * (profile.size() - 1)
		var i := mini(floori(t), profile.size() - 2)
		var target := lerpf(profile[i], profile[i + 1], smoothstep(0.0, 1.0, t - i))
		return lerpf(target, height, smoothstep(HALF_WIDTH, HALF_WIDTH + BLEND, d))


var sites: Dictionary[Vector2, Vector2] = {}
var directions: Dictionary[Vector2, Vector2] = {}
var _columns: Dictionary[int, Array] = {}


func add(request: Vector2, lane: Lane) -> void:
	sites[request] = lane.site
	directions[lane.site] = lane.direction
	var margin := HALF_WIDTH + BLEND
	var start := floori((lane.site.x - LENGTH - margin) / COLUMN)
	var end := floori((lane.site.x + margin) / COLUMN)
	for column in range(start, end + 1):
		if not _columns.has(column):
			_columns[column] = []
		_columns[column].append(lane)


func grade(x: float, z: float, height: float) -> float:
	var column := floori(x / COLUMN)
	if _columns.has(column):
		for lane: Lane in _columns[column]:
			if not lane.profile.is_empty():
				height = lane.grade(Vector2(x, z), height)
	return height


func distance_to(p: Vector2) -> float:
	var column := floori(p.x / COLUMN)
	var d := INF
	if _columns.has(column):
		for lane: Lane in _columns[column]:
			d = minf(d, lane.distance_to(p))
	return d
