extends "res://scripts/test/badlands_cliff_rocks.gd"

## The six contour pieces use the Badlands fitter's unit footprint. The named
## formations below are in metres, with +Z pointing out of the cliff.
enum { SPLIT = FIRST + VARIANTS, OVERHANG, COLLAPSE, GATE, SLIDE, SHINGLE }
const ROOF := SHINGLE + 1
const Plan := preload("res://scripts/test/canyons_plan.gd")
var feature_boxes: Dictionary[int, AABB] = {}
var spire_hulls: Dictionary[int, PackedVector2Array] = {}
var spire_outlines: Dictionary[int, Outline] = {}
var bank_faces: Dictionary[int, PackedVector3Array] = {}


# Keep just the vertices used by the broad beds and cap. These arrays are
# shared by the strip workers, which never need to read a mesh back from the GPU.
class Outline:
	var points := PackedVector3Array()
	var indices := PackedInt32Array()

	func _init(model: Builder, coarse: PackedInt32Array) -> void:
		var remap := {}
		for i in coarse:
			if not remap.has(i):
				remap[i] = points.size()
				points.append(model._points[i])
			indices.append(remap[i])


func _init(transfer: Array[PackedByteArray] = []) -> void:
	_irradiance = transfer
	super()
	for id in range(SPLIT, SHINGLE + 1):
		var model := Builder.new(id)
		match id:
			SPLIT:
				# One broken crown. Leave sky between the two leaning tips.
				model.rock(Vector3(0, -6, -2), Vector3(24, 18, 17), LEDGES, 22, 0.05, -0.06)
				model.rock(Vector3(-9, -4, 0), Vector3(11, 51, 13), BUTTRESS, 24, -0.28, -0.09)
				model.rock(Vector3(8, -6, 2), Vector3(10, 41, 11), SPIRE, 22, 0.18, 0.16)
				model.rock(Vector3(-4, -7, 9), Vector3(8, 28, 7), BLADE, 16, -0.21, -0.09)
			OVERHANG:
				# Narrow foot, deep alcove and a pair of cantilevered beds.
				model.rock(Vector3(0, -5, -2), Vector3(25, 39, 11), LEDGES, 24, -0.14, 0.03)
				model.rock(Vector3(-2, 27, 4), Vector3(26, 8, 11), CAPROCK, 24, 0.05, -0.15)
				model.rock(Vector3(-5, 33, 7), Vector3(21, 6, 13), CAPROCK, 24, -0.09, 0.18)
				model.rock(Vector3(-8, 36, -1), Vector3(15, 15, 9), LEDGES, 18, 0.36, -0.02)
			COLLAPSE:
				# Displaced slices of a slipped wall, ending in a tilted slab.
				model.rock(Vector3(-15, -6, 0), Vector3(16, 54, 13), BUTTRESS, 20, -0.33, 0.16)
				model.rock(Vector3(6, -5, 3), Vector3(14, 40, 10), BLOCK, 18, 0.68, 0.33)
				model.rock(Vector3(1, -4, 7), Vector3(21, 25, 9), PLATE, 17, -0.14, -0.40)
				model.rock(Vector3(16, -3, 11), Vector3(10, 14, 7), SHARD, 12, 0.34, 0.49)
				model.rock(Vector3(-9, -2, 14), Vector3(10, 9, 6), PLATE, 12, -0.18, -0.47)
			GATE:
				model.rock(Vector3(-3, -9, 0), Vector3(14, 96, 12), BLADE, 23, -0.31, 0.06)
				model.rock(Vector3(9, -6, -3), Vector3(9, 61, 11), BUTTRESS, 19, 0.09, -0.12)
				model.rock(Vector3(1, -5, 4), Vector3(20, 29, 10), LEDGES, 19, -0.12, 0.11)
			SLIDE:
				model.rock(Vector3(-3, -1, -2), Vector3(6, 11, 4), BLOCK, 13, 0.34, -0.35)
				model.rock(Vector3(4, -1, -1), Vector3(6, 7.5, 4), PLATE, 12, 0.18, 0.26)
				model.rock(Vector3(0, -0.5, 2), Vector3(5, 3, 2), SHARD, 10, -0.31, -0.45)
			SHINGLE:
				_slab(model, 2)
				# Keep the slab, but let the board skim over the loose chips.
				bank_faces[id] = model.silhouette()
				for i in 10:
					var chip := 0.74 + 0.37 * sin(i * 4.7)
					var p := Vector3(0.94 * i - 4.0, 0.0, 2.6 + sin(i * 2.1))
					model.rock(p, Vector3(1.0, 0.68, 0.75) * chip, SHARD, 7, 0.1, 0.21)
		if id != SHINGLE:
			bank_faces[id] = model.silhouette()
		var mesh := _finish_rock(id, model, null, 0.12 if id >= SLIDE else 0.42)
		_meshes[id] = mesh
		feature_boxes[id] = mesh.get_aabb()
		_cache_footprint(id, model)
		if id in [SPLIT, OVERHANG, GATE]:
			spire_outlines[id] = Outline.new(model, model._distant)
	feature_boxes.make_read_only()
	spire_hulls.make_read_only()
	spire_outlines.make_read_only()
	bank_faces.make_read_only()


func _finish_rock(id: int, model: Builder, material: Material, error: float) -> ArrayMesh:
	if model is CliffBuilder:
		# Follow the projecting sandstone beds without catching every fissure.
		bank_faces[id] = model.silhouette(model.skyline)
	return super._finish_rock(id, model, material, error)


func append_geometry(id: int, placement: Transform3D, faces: PackedVector3Array,
		shadows: PackedVector3Array) -> void:
	# Loose boulders already have a simplified outline with separate caps
	# for each rock. Keep gaps between pieces and leave small rubble free.
	if _shadows.has(id):
		var outline := placement * _shadows[id]
		faces.append_array(outline)
		shadows.append_array(outline)


# A box includes the empty corners beside each rounded buttress. Cache the
# actual outline once so workers can fit the exposed stone right up to the toe.
func _cache_footprint(id: int, model: Builder) -> void:
	var footprint := PackedVector2Array()
	for p in model._points:
		footprint.append(Vector2(p.x, p.z))
	spire_hulls[id] = Geometry2D.convex_hull(footprint)


## Horizontal sweep across the wash. The long axis is Z, with a vaulted,
## broken underside. Bake once per profile, then scale to the banks on site.
static func build_roof(kind: Plan.Roof) -> Builder:
	var model := Builder.new(ROOF + kind)
	var profile := PackedVector2Array([
		Vector2(49, 12), Vector2(40, 7), Vector2(38, 3), Vector2(29, 0),
		Vector2(15, 1), Vector2(3, -1), Vector2(-8, 2), Vector2(-22, 0),
		Vector2(-34, 2), Vector2(-39, 7), Vector2(-48, 9), Vector2(-45, 15),
		Vector2(-50, 17), Vector2(-51, 22), Vector2(-42, 25), Vector2(-40, 36),
		Vector2(-35, 44), Vector2(-18, 48), Vector2(8, 51), Vector2(34, 43),
		Vector2(41, 35), Vector2(40, 29), Vector2(51, 24), Vector2(48, 19),
		Vector2(43, 17), Vector2(50, 15)])
	var rings: Array[PackedVector3Array] = []
	var tones := PackedFloat32Array()
	var tilt := 12.0 if kind == Plan.Roof.SLAB else 3.0
	var height: float = [1.0, 0.64, 0.52, 1.52][kind]
	for row in 49:
		var t := (row - 24.0) / 24.0
		var ring := PackedVector3Array()
		var drop := 26.0 * smoothstep(0.32, 1.0, absf(t))
		var seam := 5.4 * pow(maxf(0.0, cos(t * 18.0 + kind)), 5)
		for i in profile.size():
			var p := profile[i]
			var erosion := 1.7 * sin(11.0 * t + p.y * 0.08 + kind) + model._rng.randf_range(-1.4, 1.4)
			var x := p.x * (1.0 + 0.24 * t * t) + 9.0 * t + signf(p.x) * (erosion - seam)
			var y := p.y * height + tilt * t + erosion - drop * (1.0 - smoothstep(3.0, 34.0, p.y))
			ring.append(Vector3(x, y, 100.0 * t))
			tones.append(clampf(0.74 + 0.009 * p.y - seam * 0.055 + 0.04 * erosion, 0.38, 1.1))
		rings.append(ring)
	model.sweep(rings, tones, 0.0, true)
	# Split the crown into offset slabs and leave fins on one shoulder.
	model.rock(Vector3(-6, 43 * height, 14), Vector3(42, 26 * height, 82), CAPROCK, 26, 0.09, 0.23)
	model.rock(Vector3(13, 35 * height, -56), Vector3(32, 51 * height, 30), LEDGES, 25, -0.24, -0.18)
	model.rock(Vector3(12, 42 * height, 52), Vector3(21, 34 * height, 28), BUTTRESS, 22, 0.36, 0.16)
	if kind == Plan.Roof.VAULT:
		model.rock(Vector3(-14, 62, 17), Vector3(34, 118, 57), LEDGES, 27, -0.36, 0.12)
		model.rock(Vector3(14, 58, -34), Vector3(26, 136, 32), BLADE, 24, 0.26, -0.26)
	model.prepare_surface(0.55)
	return model


func _build_face(variant: int) -> CliffBuilder:
	var model := _eroded_face(variant)
	_cache_footprint(FIRST + variant, model)
	# One row per resistant bed, with the same foot and crown as the close face.
	var outline := PackedInt32Array()
	Builder._connect(outline, 0, model.profiles[0].size(), model.profiles.size(), true, 8, 6)
	spire_outlines[FIRST + variant] = Outline.new(model, outline)
	return model
