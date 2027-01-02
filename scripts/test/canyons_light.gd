extends Resource

## Indexed by Plan.Roof. The terrain worker and rider share read-only coverage grids.
## Each grid extends one full span length either side of the roof centre.
const Plan := preload("res://scripts/test/canyons_plan.gd")
const SIDE := 65
const CROSSING_EXTENT := Vector2(104.0, 64.0)
@export_storage var meshes: Array[ArrayMesh]
@export_storage var coverage: Array[PackedByteArray]
@export_storage var crossing_transfer: Array[PackedByteArray]
@export_storage var crossing_coverage: Array[PackedByteArray]


func shelter(span: Plan.Span, point: Vector3) -> float:
	if span.crossing:
		# Undo the bend of the wash, keeping the diagonal across it.
		var bridge := span.crossing
		var uv := Vector2(point.x + bridge.west, point.z - bridge.wash_z(-point.x)) / CROSSING_EXTENT
		var margin := maxf(absf(uv.x), absf(uv.y))
		if margin >= 1.0 or point.y >= span.soffit + 4.0:
			return 0.0
		var under := 1.0 - smoothstep(span.soffit - 3.0, span.soffit + 4.0, point.y)
		var grid := crossing_coverage[bridge.light_profile()]
		return sample_grid(grid, uv.x, uv.y) * under * (1.0 - smoothstep(0.68, 1.0, margin))
	var x := (point.x + span.west) / span.length
	var z := (point.z - span.z) / span.radius
	if absf(x) >= 1.0 or absf(z) >= 1.0:
		return 0.0
	# Sample irradiance at the mesh vertices, independent of material UVs.
	# Ease out at the buried shoulders and above the roof line.
	var edge := (1.0 - smoothstep(0.68, 1.0, absf(x))) * (1.0 - smoothstep(0.56, 0.94, absf(z)))
	var below := 1.0 - smoothstep(span.soffit - 5.0, span.soffit + 7.0, point.y)
	return sample_grid(coverage[span.kind], x, z) * edge * below


# Continuous sky occlusion between probes. The material UVs remain unchanged.
static func sample_grid(grid: PackedByteArray, x: float, z: float) -> float:
	var u := (x + 1.0) * (0.5 * (SIDE - 1))
	var v := (z + 1.0) * (0.5 * (SIDE - 1))
	var col := mini(int(u), SIDE - 2)
	var row := mini(int(v), SIDE - 2)
	var i := row * SIDE + col
	var near_row := lerpf(grid[i], grid[i + 1], u - col)
	var far_row := lerpf(grid[i + SIDE], grid[i + SIDE + 1], u - col)
	return lerpf(near_row, far_row, v - row) / 255.0
