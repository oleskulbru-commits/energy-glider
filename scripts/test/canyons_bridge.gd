extends RefCounted

## A diagonal sandstone crossing. The wash and the ramps are ordinary
## terrain. Only the unsupported section needs a second surface.
const HALF_SPAN := 72.0
const HALF_DECK := 11.0
const DECK := 28.0
const SOFFIT := 19.0
const SHOULDER := 34.0
const APPROACH := 154.0

var west: float
var half_run: float
var bend: float


func _init(center: float, run: float, amplitude: float) -> void:
	west = center
	half_run = run * 0.5
	bend = amplitude


func wash_z(at: float) -> float:
	var curve := cos(PI * 0.5 * clampf((at - west) / half_run, -1.0, 1.0))
	return bend * curve * curve


func upper_z(at: float) -> float:
	return wash_z(at) + upper_offset(at)


func upper_offset(at: float) -> float:
	var d := at - west
	var across := sin(PI * 0.5 * clampf(d / HALF_SPAN, -1.0, 1.0))
	var split := 1.0 - smoothstep(HALF_SPAN + APPROACH, HALF_SPAN + APPROACH + 108.0, absf(d))
	return -signf(bend) * SHOULDER * across * split


func floor_height(at: float, across: float, bed: float, envelope: float) -> float:
	var d := at - west
	var run := absf(d)
	# Both abutments reach across the opening. Farther out only the
	# approach side rises, so the player can read the split from the sand.
	var side := signf(bend * across)
	var mount := 1.0 - smoothstep(12.0, HALF_SPAN, side * d)
	var ramp := 1.0 - smoothstep(HALF_SPAN, HALF_SPAN + APPROACH, run)
	var shelf := smoothstep(10.0, 23.0, absf(across)) * mount
	var ravine := (1.0 - smoothstep(10.0, 23.0, absf(across))) * (1.0 - smoothstep(HALF_SPAN, HALF_SPAN + APPROACH, run))
	# Bury the last few metres of deck in the rock on each bank.
	var lip := 0.28 * smoothstep(HALF_SPAN - 20.0, HALF_SPAN, run)
	var height := 8.0 - 11.0 * ravine + (DECK - 8.0 + lip) * ramp * shelf
	return lerpf(bed, height, envelope * (1.0 - smoothstep(46.0, 60.0, absf(across))))


func on_deck(at: float, z: float) -> bool:
	return absf(at - west) <= HALF_SPAN and absf(z - upper_z(at)) <= HALF_DECK


func light_profile() -> int:
	return int(bend > 0.0)


## Sweep ledges around the arch. The centre stays level across the full
## riding width, with eroded rock on the cheeks and a heavier springing
## at the banks. Render and collision consume these same triangles.
func build_mesh(transfer := PackedByteArray()) -> ArrayMesh:
	const ROWS := int(HALF_SPAN) + 1
	var outline := PackedVector2Array([
		Vector2(-23, 0), Vector2(-19, 0), Vector2(0, 0), Vector2(19, 0), Vector2(23, 0),
		Vector2(27, -0.6), Vector2(28, -1.8), Vector2(26, -2.3), Vector2(27, -3.1),
		Vector2(25, -4.5), Vector2(28, -5), Vector2(27, -6), Vector2(22, -7.8),
		Vector2(16, -8.6), Vector2(4, -9), Vector2(-12, -8.7), Vector2(-20, -8.2),
		Vector2(-24, -7.2), Vector2(-27, -5.3), Vector2(-25, -4.7), Vector2(-26, -4),
		Vector2(-25, -2.6), Vector2(-28, -1.8), Vector2(-27, -0.8)])
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var colors := PackedColorArray()
	var channels := PackedVector2Array()
	var count := outline.size()
	for row in ROWS:
		var d := lerpf(-HALF_SPAN, HALF_SPAN, float(row) / (ROWS - 1))
		var center := upper_z(west + d)
		var wash := wash_z(west + d)
		for i in count:
			var p := outline[i]
			p.x *= HALF_DECK / 23.0
			if i > 4:
				var seam := sin(d * 0.27 + p.y * 0.1) + 0.55 * sin(d * 0.84 + p.x)
				var rib := sin(d * 0.10 + signf(p.x)) * 2.3 + seam
				p.x += signf(p.x) * rib * 0.48
				var span := absf(center + p.x - wash)
				p.y *= 1.0 + 1.55 * smoothstep(12.0, 31.0, span) + 0.06 * seam
			var a := vertices.size()
			vertices.append(Vector3(-d, DECK - SOFFIT + p.y, center - bend + p.x))
			# Use the same two sediment coordinates as the approach triangles.
			channels.append(Vector2(wash, center))
			colors.append(Color(1, 0, 0, 1))
			if row == ROWS - 1:
				continue
			var b := row * count + (i + 1) % count
			indices.append_array(PackedInt32Array([a, b, a + count, b, b + count, a + count]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var profile := PackedVector2Array()
	profile.resize(vertices.size())
	profile.fill(Vector2(0, 1))
	arrays[Mesh.ARRAY_TEX_UV] = profile
	arrays[Mesh.ARRAY_TEX_UV2] = channels
	arrays[Mesh.ARRAY_COLOR] = colors
	if not transfer.is_empty():
		arrays[Mesh.ARRAY_CUSTOM0] = transfer
	arrays[Mesh.ARRAY_NORMAL] = ChunkBuilder._compute_normals_from_indices(vertices, indices)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
