extends RefCounted

## A biome owns whole columns of the shared campaign grid. A tower still
## belongs to the biome on its approach. Leave its departure pad and boss
## arena intact before switching to the next generator.
const World := preload("res://scripts/game/world_generator.gd")
const Corridors := preload("res://scripts/terrain/departure_corridors.gd")
const Route := World.Route
const Spec := World.Spec
const SIZE := ChunkBuilder.CHUNK_SIZE
const BLEND := 320.0
const APPROACH_COLUMNS := 5

var entry: Crossing
var departure: Crossing
var east_m: float
var west_m: float
var anchor_m: float
var layout: Route.Stretch
var corridors: Corridors
var first_column: int
var end_column: int
var _entry_x: float
var _exit_x: float
var _exit_blend: float


static func boundary_after(visit: Route.Stretch) -> float:
	var extra := 300.0
	match visit.biome:
		Spec.Biome.CANYONS:
			extra = 820.0 # opening and headlands beyond the final tower
		Spec.Biome.BADLANDS, Spec.Biome.SALT_FLATS:
			extra = 560.0
	if visit.following == -1:
		return ceilf((visit.origin_m + visit.length_m + extra) / SIZE) * SIZE
	var next_length := World.Schedule.DISTANCE_SCHEDULE_M[visit.legs[-1].tower]
	var tower := visit.origin_m + visit.length_m
	# Keep room for the arrival. A very short Canyon -> Fractures leg can
	# otherwise lose most of a crossing to rounding up to the next column.
	extra = minf(extra, next_length - 810.0)
	var boundary := ceilf((tower + extra) / SIZE) * SIZE
	if visit.following == Spec.Biome.FRACTURED_WASTELAND and tower + next_length - boundary < 810.0:
		if boundary - SIZE >= tower + 300.0:
			return boundary - SIZE
	return boundary


func _init(visit: Route.Stretch, start_m: float, finish_m: float) -> void:
	east_m = start_m
	west_m = finish_m
	anchor_m = start_m
	# The canyon's foothills extend east of the descent. Give them room
	# without consuming the minimum turning distance of its first reach.
	if visit.biome == Spec.Biome.CANYONS:
		var first := visit.legs[0]
		var clearance := 1000.0 + (360.0 if first.boss else 0.0)
		if BossDirector.is_boss_tower(first.tower - 1):
			clearance += 180.0
		var latest := floorf((visit.origin_m + first.end_m - clearance) / SIZE) * SIZE
		anchor_m = minf(start_m + 768.0, latest)
	_entry_x = anchor_m - east_m
	_exit_x = anchor_m - west_m
	_exit_blend = clampf(west_m - visit.origin_m - visit.length_m - 50.0, 160.0, 520.0)
	first_column = roundi(_exit_x / SIZE)
	end_column = roundi(_entry_x / SIZE)
	layout = _local_layout(visit)


## Rebase only the terrain plan. Preserve the campaign plan and the exact
## absolute X of every tower, including repeat visits and uneven leg lengths.
func _local_layout(visit: Route.Stretch) -> Route.Stretch:
	var result := Route.Stretch.new()
	result.biome = visit.biome
	result.previous = visit.previous
	result.following = visit.following
	result.seed_value = visit.seed_value
	result.regions = visit.regions
	result.origin_m = anchor_m
	var shift := visit.origin_m - anchor_m
	for source in visit.legs:
		var leg := Route.Leg.new()
		leg.tower = source.tower
		leg.boss = source.boss
		leg.difficulty = source.difficulty
		leg.seed_value = source.seed_value
		leg.start_m = result.length_m
		leg.end_m = source.end_m + shift
		result.length_m = leg.end_m
		result.legs.append(leg)
	return result


func influence(x: float) -> float:
	var inside := _entry_x - x
	var exit := x - _exit_x
	if inside >= BLEND and exit >= _exit_blend:
		return 1.0
	return smoothstep(8.0, BLEND, inside) * smoothstep(8.0, _exit_blend, exit)


## Cover the long approaches where the local biome hasn't emerged yet.
## End on a whole tile and never overlap a second crossing on short visits.
func configure_ground(mesh: MeshInstance3D, column: int) -> void:
	var from_entry := end_column - column - 1
	var from_exit := column - first_column
	var reach := mini(APPROACH_COLUMNS, floori((end_column - first_column) * 0.5))
	var edge := entry if from_entry < from_exit else departure
	if edge and mini(from_entry, from_exit) < reach:
		mesh.set_instance_shader_parameter("crossing", edge.parameters())
		mesh.set_instance_shader_parameter("crossing_reach", reach * SIZE)


func grade(x: float, z: float, height: float) -> float:
	var weight := influence(x)
	if weight < 1.0:
		var edge := entry if _entry_x - x < x - _exit_x else departure
		if edge:
			height = lerpf(edge.height(x - anchor_m, z), height, weight)
	return corridors.grade(x - anchor_m, z, height) if corridors else height


func departure_distance(p: Vector2) -> float:
	return corridors.distance_to(Vector2(p.x - anchor_m, p.y)) if corridors else INF


func blocks_rock(p: Vector2, radius: float) -> bool:
	return departure_distance(p) < Corridors.HALF_WIDTH + radius


## Both generators sample this same world-space profile at their common edge.
## The slow undulations stay rideable on the centre line. Flanking shelves
## inherit the section's geology without extending any cliffs or chasms.
class Crossing extends RefCounted:
	const RADIUS := 170.0
	# Centre undulation and outer shoulder height in metres.
	const PROFILE := {
		Spec.Biome.DUNES: Vector2(2.0, 4.0),
		Spec.Biome.BADLANDS: Vector2(1.3, 12.0),
		Spec.Biome.CANYONS: Vector2(0.9, 18.0),
		Spec.Biome.SALT_FLATS: Vector2(0.36, 0.7),
		Spec.Biome.FRACTURED_WASTELAND: Vector2(0.8, 6.0),
	}
	var x: float
	var source: Spec.Biome
	var target: Spec.Biome
	var phase: float
	var _start: Vector2
	var _end: Vector2

	func _init(visit: Route.Stretch, at_m: float) -> void:
		x = -at_m
		source = visit.biome
		target = visit.following as Spec.Biome
		_start = PROFILE[source]
		_end = PROFILE[target]
		phase = TAU * float(hash([visit.seed_value, source, target, at_m]) % 65536) / 65536.0

	func parameters() -> Vector4:
		return Vector4(x, source, target, phase)

	func fraction(world_x: float) -> float:
		return smoothstep(-RADIUS, RADIUS, x - world_x)

	func height(world_x: float, z: float) -> float:
		# Every mesh density has an 8 m lattice. Match its chords across
		# 65, 97 and 129 vertex tiles to prevent T-junction cracks.
		var row := floorf(z / 8.0) * 8.0
		var west := x - world_x
		var relief := _start.lerp(_end, fraction(world_x))
		var a := _profile(west, row, relief)
		var b := _profile(west, row + 8.0, relief)
		return lerpf(a, b, (z - row) / 8.0)

	func _profile(west: float, z: float, relief: Vector2) -> float:
		var wash := sin(0.017 * west + 0.012 * z + phase)
		var ripple := cos(0.031 * west - 0.022 * z - 2.0 * phase)
		var side := absf(z + 22.0 * wash)
		var shelf := smoothstep(48.0, 178.0, side) * smoothstep(-0.72, 0.81, wash + 0.45 * ripple)
		return 8.5 + relief.x * (wash + 0.37 * ripple) + relief.y * shelf


## Broad terrain shapes layered on the existing per-level dune noise. Both
## the mesh workers and the board use the same profiles in world space.
class DuneProfile:
	enum Zone { DRIFTS, SWALES, CROSSWINDS, CRESCENTS, RIDGES }
	const REGION_NAMES := ["Drifts", "Swales", "Crosswinds", "Crescents", "Ridges"]
	# Fraction of pale ochre in the red sand reflected by each landform.
	const OCHRE := [0.83, 0.32, 0.16, 0.64, 0.44]
	var visit: Route.Stretch
	var edges: Vector4
	var radius: float
	var scale: float
	var crosswind: float
	var landmark: Vector2

	func _init(layout: Route.Stretch) -> void:
		visit = layout
		edges = visit.regions.cuts * visit.length_m
		radius = minf(300.0, 0.06 * visit.length_m)
		scale = 0.72 + 0.28 * visit.regions.variant
		crosswind = visit.regions.side * (1.30 - 0.30 * visit.regions.variant)
		landmark = Vector2(visit.regions.landmark_west(visit.legs), visit.regions.side * 214.0)

	func height(west: float, z: float, base: float) -> float:
		var weight := smoothstep(0.0, BLEND, west)
		# Leave the starter hill and every takeoff, pad and boss arena alone.
		if visit.origin_m == 0.0:
			weight *= smoothstep(500.0, 740.0, west)
		for leg in visit.legs:
			var distance := absf(leg.end_m - west)
			if distance < 600.0:
				weight *= smoothstep(430.0, 600.0, distance) if leg.boss else smoothstep(90.0, 260.0, distance)
		if weight <= 0.0:
			return base
		var order := visit.regions.order
		var slot := _slot(west)
		var across := z * crosswind
		var offset := _relief(order[slot], west, across)
		if slot + 1 < order.size() and west > edges[slot] - radius:
			var blend := smoothstep(-radius, radius, west - edges[slot])
			offset = lerpf(offset, _relief(order[slot + 1], west, across), blend)
		if absf(west - landmark.x) < 172.0:
			# A buried impact ring with a low, wind-eroded eastern rim.
			var delta := Vector2(west, z) - landmark
			var r := delta.length()
			offset += (13.0 + delta.x * 0.038) * (1.0 - smoothstep(0.0, 63.0, absf(r - 106.0)))
			offset -= 5.0 * (1.0 - smoothstep(12.0, 88.0, r))
		return base + weight * offset

	func _slot(west: float) -> int:
		var slot := 0
		while slot + 1 < visit.regions.order.size() and west >= edges[slot] + radius:
			slot += 1
		return slot

	func region_name(west: float) -> String:
		# Change the title halfway through the same blend as the sand.
		var slot := _slot(west)
		if slot + 1 < visit.regions.order.size() and west >= edges[slot]:
			slot += 1
		return REGION_NAMES[visit.regions.order[slot]]

	func ochre(west: float) -> float:
		var order := visit.regions.order
		var slot := _slot(west)
		var value: float = OCHRE[order[slot]]
		if slot + 1 < order.size() and west > edges[slot] - radius:
			var blend := smoothstep(-radius, radius, west - edges[slot])
			value = lerpf(value, OCHRE[order[slot + 1]], blend)
		return value

	func _relief(zone: int, west: float, z: float) -> float:
		match zone:
			Zone.SWALES:
				return 5.4 * scale * sin(west * 0.009 + sin(z * 0.012))
			Zone.CROSSWINDS:
				return 2.6 * scale * sin(west * 0.028 + z * 0.019 + sin(0.014 * west))
			Zone.CRESCENTS:
				var lip := cos(west * 0.021 + 1.9 * cos(z * 0.017))
				return 6.8 * scale * (smoothstep(-0.65, 1.0, lip) - 0.5)
			Zone.RIDGES:
				return 7.4 * scale * sin(west * 0.014 - 0.006 * z + sin(z * 0.015))
		return 1.5 * scale * sin(0.014 * west + 0.008 * z)


class Dunes extends DuneHeight:
	var joins: Array[Crossing]
	var profiles: Array[DuneProfile]
	var corridors: Corridors

	func _init(value: int, edges: Array[Crossing], fields: Array[DuneProfile] = []) -> void:
		super(value)
		joins = edges
		profiles = fields

	func sample_height(x: float, z: float) -> float:
		var height := super.sample_height(x, z)
		for profile in profiles:
			var west := -x - profile.visit.origin_m
			if west >= 0.0 and west <= profile.visit.length_m:
				height = profile.height(west, z, height)
				break
		for edge in joins:
			var d := absf(x - edge.x)
			if d < BLEND:
				height = lerpf(edge.height(x, z), height, smoothstep(8.0, BLEND, d))
				break
		return corridors.grade(x, z, height) if corridors else height
