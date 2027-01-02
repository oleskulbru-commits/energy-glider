extends RefCounted

## Visual geology below the riding surface. Keep it in a separate batch
## from the playable outcrops so it never enters the terrain collision soup.
const Rocks := preload("res://scripts/test/fractured_rock_formations.gd")
const Light := preload("res://scripts/test/fractured_light.gd")
enum { BUTTRESS, SLUMP }
var _pillars: Array[Transform3D] = []
var _blocks: Array[Transform3D] = []
var _rims := [PackedFloat32Array(), PackedFloat32Array()]
var _points := PackedVector3Array()
var _uv := PackedVector2Array()
var _colors := PackedColorArray()
var _normals := PackedVector3Array()
var _indices := PackedInt32Array()
# Pairs of relative depth and projection. Recessed beds intermittently
# disappear behind the original wall, exposing deep vertical joints.
const STRIP := [Vector2(0, -0.2), Vector2(0.08, 0.65), Vector2(0.13, 0.93),
	Vector2(0.165, 0.52), Vector2(0.29, 0.16), Vector2(0.32, 0.76),
	Vector2(0.39, 1.05), Vector2(0.47, 0.46), Vector2(0.63, 0.24),
	Vector2(0.70, 1.17), Vector2(0.83, 0.64), Vector2(1.0, -0.25)]


class DeepRock extends Rocks:
	# Reuse the canyon cuts and fracture profiles, starting at their second
	# LOD. No rider ever gets close enough to inspect the highest LOD.
	func build(kind: int, material: Material, lighting: Light) -> ArrayMesh:
		_wear.frequency = 1.0
		_wear.fractal_octaves = 2
		if kind == BUTTRESS:
			_block(Vector3.ZERO, Vector3(0.75, 1.0, 0.93), Vector2(-0.31, 0.19), 2, 24, 4)
			_block(Vector3(0.6, -0.13, -0.38), Vector3(0.41, 0.69, 0.55), Vector2(0.2, -0.38), 5, 16, 2)
		else:
			_block(Vector3.ZERO, Vector3.ONE, Vector2(0.48, 0.33), 3, 24, 3)
		_indices = _distant
		return lighting.finish(self, material, 0.023, Light.DEEP + kind)

	func _lods(error_m: float) -> Dictionary:
		return {error_m: _skyline, error_m * 3.0: _horizon}


func add_wall(center: Vector3, points: PackedVector3Array, uv: PackedVector2Array,
		anchors: PackedInt32Array, beds: int, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(roundi(center.x), seed_value + 3323, roundi(center.z)))
	var intercept := rng.randf_range(1.0, 24.0)
	var stride := 2 * beds - 1
	var phase := rng.randf_range(-PI, PI)
	var tone := rng.randf_range(0.08, 0.91)
	# The last bed marks the start of the vertical extrusion. Sink the
	# roots into it and let the shorter broken blocks lean out of the face.
	for i in anchors.size():
		var k := anchors[i] + stride
		var p := points[k]
		var rim := p.y + uv[k].y
		var out := Vector3(p.x - center.x, 0, p.z - center.z).normalized()
		_cut_face(p, out, uv[k], phase, tone, i > 0)
		if i == anchors.size() - 1 or uv[k].x < intercept or out.is_zero_approx():
			continue
		intercept = uv[k].x + rng.randf_range(17.0, 36.0)
		var frame := Basis.looking_at(out) * Basis(Vector3.UP, rng.randf_range(-0.31, 0.31))
		var width := rng.randf_range(4.3, 11.2)
		var height := rng.randf_range(11.0, 24.0)
		var dip := rng.randf_range(-0.25, 0.25)
		var crown := maxf(uv[k].y + 0.5, rng.randf_range(31.0, 48.0))
		p.y = rim - crown - height
		var size := Vector3(width, height, rng.randf_range(6.0, 12.5))
		var lean := frame * Basis(Vector3.BACK, dip) * Basis(Vector3.RIGHT, -0.21)
		_pillars.append(Transform3D(lean * Basis.from_scale(size), p))
		_rims[BUTTRESS].append(rim)
		if rng.randf() < 0.65:
			var chunk := p + frame.x * (width * rng.randf_range(-0.95, 0.95))
			chunk.y = rim - maxf(uv[k].y + 5.0, rng.randf_range(41.0, 79.0))
			var attitude := frame * Basis(Vector3.RIGHT, -0.64) * Basis(Vector3.BACK, rng.randf_range(-0.7, 0.7))
			var extent := Vector3(width * 0.91, 0.47 * width, rng.randf_range(5.1, 11.9))
			_blocks.append(Transform3D(attitude * Basis.from_scale(extent), chunk))
			_rims[SLUMP].append(rim)


func _cut_face(p: Vector3, direction: Vector3, start: Vector2, phase: float, tone: float, join: bool) -> void:
	# Use world positions for all variation. The duplicated UV seam then
	# cuts exactly the same silhouette at both ends of the perimeter.
	var split := sin(0.46 * p.x + 0.31 * p.z + phase) + 0.63 * sin(0.57 * p.z - 0.19 * p.x)
	var throw := sin(p.x * 0.132 - p.z * 0.212 + phase) + 0.36 * split
	var depth := maxf(34.0, 98.0 - start.y + 11.0 * throw)
	var scale := 3.9 + 1.6 * split + 0.57 * throw
	var base := _points.size()
	for j in STRIP.size():
		var cut: Vector2 = STRIP[j]
		var drop := cut.x * depth * (1.0 + 0.085 * sin(phase + 5.0 * cut.x + throw))
		var reach := cut.y * scale - 0.65 + 0.36 * sin(split + cut.x * 15.0)
		# Reserve the playable opening above the fatal depth.
		reach *= lerpf(0.14, 1.0, smoothstep(27.0, 38.0, start.y + drop))
		_points.append(p + direction * reach - Vector3.UP * drop)
		_uv.append(start + Vector2(0.0, drop))
		_colors.append(Color(1.0, 0.46 - 0.18 * cut.y, tone))
		_normals.append(direction)
		if join and j > 0:
			var b := base + j
			var a := b - STRIP.size()
			_indices.append_array(PackedInt32Array([a-1, a, b, a-1, b, b-1]))


static func instances(mesh: ArrayMesh, placements: Array[Transform3D], rims: PackedFloat32Array) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = placements.size()
	for i in placements.size():
		batch.set_instance_transform(i, placements[i])
		batch.set_instance_custom_data(i, Color(rims[i], 1.0, 0.0, 1.0))
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	return node


func attach(chunk: Node3D, models: Array[ArrayMesh], material: Material, wall: Material, lighting: Light) -> void:
	if not _indices.is_empty():
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _points
		arrays[Mesh.ARRAY_NORMAL] = _normals
		arrays[Mesh.ARRAY_TEX_UV] = _uv
		arrays[Mesh.ARRAY_COLOR] = _colors
		arrays[Mesh.ARRAY_INDEX] = _indices
		var skin := ArrayMesh.new()
		skin.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var face := MeshInstance3D.new()
		face.name = "DeepBeds"
		face.mesh = skin
		face.material_override = wall
		face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		face.visibility_range_end = 245.0
		chunk.add_child(face)
	if models.is_empty():
		for kind in 2:
			models.append(DeepRock.new(819 + kind).build(kind, material, lighting))
	for kind in 2:
		var placements := _pillars if kind == BUTTRESS else _blocks
		if placements.is_empty():
			continue
		var node := instances(models[kind], placements, _rims[kind])
		node.name = "FaultPillars" if kind == BUTTRESS else "SlippedBlocks"
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = 285.0
		chunk.add_child(node)
