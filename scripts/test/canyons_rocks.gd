extends "res://scripts/test/badlands_cliff_rocks.gd"

## The six contour pieces use the Badlands fitter's unit footprint. The named
## formations below are in metres, with +Z pointing out of the cliff.
enum { SPLIT = FIRST + VARIANTS, OVERHANG, COLLAPSE, GATE, SLIDE, SHINGLE }
const ROOF := SHINGLE + 1
const Plan := preload("res://scripts/test/canyons_plan.gd")
var feature_boxes: Dictionary[int, AABB] = {}


func _init() -> void:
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
				for i in 10:
					var chip := 0.74 + 0.37 * sin(i * 4.7)
					var p := Vector3(0.94 * i - 4.0, 0.0, 2.6 + sin(i * 2.1))
					model.rock(p, Vector3(1.0, 0.68, 0.75) * chip, SHARD, 7, 0.1, 0.21)
		var mesh := model.finish(null, 0.12 if id >= SLIDE else 0.42)
		_meshes[id] = mesh
		feature_boxes[id] = mesh.get_aabb()
	feature_boxes.make_read_only()
	for kind in Plan.Roof.values():
		var span := Builder.new(ROOF + kind)
		_carve_bridge(span, kind)
		var mesh := span.finish(null, 0.55)
		_meshes[ROOF + kind] = mesh
		_faces[ROOF + kind] = mesh.get_faces()


func append_roof_collision(id: int, placement: Transform3D, faces: PackedVector3Array) -> void:
	faces.append_array(placement * _faces[id])


## Horizontal sweep across the wash. The long axis is Z, with a vaulted,
## broken underside. One mesh per profile, scaled to the two banks on site.
func _carve_bridge(model: Builder, kind: Plan.Roof) -> void:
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


func _build_face(variant: int) -> CliffBuilder:
	return _eroded_face(variant)
