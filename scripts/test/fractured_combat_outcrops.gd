extends "res://scripts/test/procedural_fractured_outcrops.gd"

## Keep the rock contacts and distant outlines of the short course.
class Weathered extends Formations:
	var _fallen_block := false

	func _block(center: Vector3, size: Vector3, dip: Vector2, variant: int, cols: int, beds: int) -> void:
		var first := _points.size()
		super._block(center, size, dip, variant, cols, beds)
		# Each six-row bed has a soft seam under a resistant lip. Only
		# sculpt the rows between the contact mesh's three-row samples.
		# Run along the tilted plane so even thin ledges stay in order.
		var phase := float(hash(center) % 919) * 0.017 + variant
		for bed in beds:
			var seam := first + (4 + bed * 6) * cols
			for i in cols:
				var angle := TAU * i / cols
				var chip := sin(phase + bed * 3.1 + angle * 13.0)
				var ledge := smoothstep(-0.67, 0.55, sin(phase + angle * 3.0 + bed * 2.4) + 0.36 * chip)
				var p := (_points[seam + i] - center) / size
				var reach := Vector2(p.x, p.z) * ledge * (0.054 + 0.021 * chip)
				var shift := size * Vector3(reach.x, dip.dot(reach), reach.y)
				_points[seam + i] -= shift
				_points[seam + i + cols] += shift * 0.68
				_points[seam + i + 3 * cols] -= shift * 0.61
				_tones[seam + i].x *= 1.0 - 0.29 * ledge
				_tones[seam + i + cols].x *= 1.0 + 0.18 * ledge

	func rock(center: Vector3, size: Vector3, profile: Array, sides: int,
			lean: float, tilt: float, basalt := 0.0, yaw := 0.0) -> void:
		_fallen_block = profile == Canyon.PLATE
		super.rock(center, size, profile, sides, lean, tilt, basalt, yaw)
		_fallen_block = false

	func sweep(rings: Array[PackedVector3Array], shades: PackedFloat32Array,
			basalt: float, close_start := false) -> void:
		var first := _indices.size()
		super.sweep(rings, shades, basalt, close_start)
		if basalt < 0.5 and not _fallen_block:
			return
		# add_teeth and _talus use the original distant indices for collision.
		# Replacing just the close triangles leaves the contact surface intact.
		_indices.resize(first)
		var end := _distant.size()
		var columns := rings[0].size()
		var skin: Array[PackedVector3Array] = []
		var tones := PackedFloat32Array()
		var phase := float(hash(rings[-1]) % 10007) * 0.001
		var height := rings[-1][0].y - rings[1][0].y
		for row in rings.size():
			var ring := rings[row]
			var center := Vector3.ZERO
			for p in ring:
				center += p
			center /= columns
			var h := (ring[0].y - rings[1][0].y) / maxf(height, 0.001)
			var edge := PackedVector3Array()
			for i in columns:
				var j := (i + 1) % columns
				var strike := phase + i * 4.39
				# Some joint lines die out within a bed. Between joints a
				# wider chamfer catches the light along the broken edge.
				var joint := 0.5 + 0.14 * sin(strike + h * 4.9) + 0.055 * sin(phase + row * 1.87)
				var split := not _fallen_block and sin(strike * 4.1) > -0.36
				var cut := 0.21 * smoothstep(-0.76, 0.9, sin(strike + h * 6.6))
				var bevel := 0.12 + 0.066 * sin(strike - 6.7 * h)
				var a := ring[i].lerp(ring[i - 1], bevel)
				var b := ring[i].lerp(ring[j], bevel)
				var c := ring[j].lerp(ring[i], 0.13)
				var steps := 5 if split else 3
				for k in steps:
					var f := joint + (k - 3) * 0.14 if split else joint
					var p := a if k == 0 else (b if k == 1 else b.lerp(c, f))
					var t := float(i) + (0.0 if k == 0 else (bevel if k == 1 else f))
					var rib := sin(phase + t * 2.7 + h * 4.1)
					var chip := sin(phase * 2.3 + t * 9.3 + h * 15.7)
					var channel := cut if k == 3 else 0.0
					var inset := channel + 0.076 * rib + 0.065 * chip
					var depth := (center - p) * inset
					depth.y = height * (0.027 * rib + 0.015 * chip - channel * 0.16) * maxf(0, h)
					edge.append(p + depth)
					var shade := lerpf(shades[row * columns + i], shades[row * columns + j], t - i)
					tones.append(shade * (1.1 + 0.14 * chip - 1.6 * channel))
			skin.append(edge)
		super.sweep(skin, tones, basalt, close_start)
		_distant.resize(end)


enum Works { LAUNCH = RIMS + 1, LANDING }
const HARDWARE := {
	Works.LAUNCH: preload("res://resources/meshes/fractured_wasteland/launch.res"),
	Works.LANDING: preload("res://resources/meshes/fractured_wasteland/landing.res"),
}
const FLAKE := [-1.24, 0.86, 0.10, 1.0, 0.38, 0.96, 0.51, 0.72, 0.64, 0.93,
		0.81, 0.94, 0.95, 0.81, 1.0, 0.49]
const SPALL := [-1.18, 0.82, 0.08, 1.0, 0.53, 0.91, 0.84, 0.67, 1.0, 0.32]
const SHELL := [-1.12, 0.96, 0.44, 1.0, 0.95, 0.56]
var _fragments := ShaderMaterial.new()


func attach(chunk: Node3D, details: Dictionary, collision: PackedVector3Array) -> void:
	var natural := details.duplicate()
	for id: int in details:
		if not HARDWARE.has(id):
			continue
		natural.erase(id)
		var batch := Talus.instances(HARDWARE[id], details[id])
		batch.name = Works.find_key(id)
		batch.material_override = _steel
		batch.visibility_range_end = 240.0
		batch.visibility_range_end_margin = 15.0
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk.add_child(batch)
	super.attach(chunk, natural, collision)


func configure(surface: ShaderMaterial, density: float) -> void:
	super.configure(surface, density)
	strata.set_shader_parameter("weathered_beds", true)
	_cascade.shader = preload("res://shaders/test/fractured_combat_sandfall.gdshader")
	_cascade.set_shader_parameter("density", density)
	_cascade.set_shader_parameter("weathering", surface.get_shader_parameter("weathering"))
	_fragments.shader = preload("res://shaders/test/fractured_spall.gdshader")
	_fragments.set_shader_parameter("density", density)
	for channel: String in ["plate_color", "plate_surface", "cliff_color", "cliff_surface", "weathering"]:
		_fragments.set_shader_parameter(channel, surface.get_shader_parameter(channel))


func set_sun(direction: Vector3) -> void:
	super.set_sun(direction)
	_fragments.set_shader_parameter("fault_sun", direction)


func set_atmosphere(atmosphere: Color) -> void:
	super.set_atmosphere(atmosphere)
	_fragments.set_shader_parameter("atmosphere", atmosphere)


func gravel() -> ArrayMesh:
	var b := Builder.new(971)
	b.rock(Vector3.ZERO, Vector3(0.96, 0.89, 0.87), SPALL, 6, -0.16, 0.24)
	# Only the near mesh needs the detached slivers.
	var end := b._distant.size()
	b.rock(Vector3(0.72, 0, -0.82), Vector3(0.33, 0.42, 0.17), SHELL, 5, 0.09, -0.33, 0.0, -0.63)
	b._distant.resize(end)
	return _lighting.finish(b, _fragments, 0.045, Light.GRAVEL)


func _model(id: int) -> ArrayMesh:
	if id == CASCADE or _models.has(id):
		return super._model(id)
	var b := Builder.new(721 + id)
	if id == SHINGLE or id == VEIN:
		# Tapered flakes, a smaller displaced piece and the chips filling
		# the broken edge. Each cluster stays inside the old rim footprint.
		var vein := id == VEIN
		b.rock(Vector3(-0.23, 0, 0.04), Vector3(0.68, 0.94, 0.73), FLAKE, 14,
				-0.16, 0.28, 1.0 if vein else 0.0, -0.34 if vein else 0.18)
		b.rock(Vector3(0.55, 0, -0.09), Vector3(0.39, 0.76, 0.47), SPALL, 10,
				0.18, -0.25, 0.0, -0.44)
		var end := b._distant.size()
		b.rock(Vector3(0.18, 0, 0.44), Vector3(0.52, 0.51, 0.32), FLAKE, 8,
				-0.09, -0.21, 0.0, 0.13)
		for i in 3:
			var x := -0.59 + i * 0.53
			var z := (0.56 if i == 2 else -0.61) + 0.15 * x
			b.rock(Vector3(x, 0, z), Vector3(0.13 + 0.04 * i, 0.49, 0.17),
					SHELL, 5, 0.11, 0.29, 0.0, x)
		b._distant.resize(end)
	else:
		# Half-buried shelves share the same worn edges above and below.
		b.rock(Vector3(0, 0.03, 0), Vector3(0.94, 0.86, 0.97), SHEET, 18, 0.09, -0.12)
		b.rock(Vector3(0.38, 0.32, -0.18), Vector3(0.48, 0.91, 0.74),
				SPLINTER if id == WEDGE else FLAKE, 13, 0.22, 0.18, 0.0, -0.19)
		b.rock(Vector3(-0.36, 0.26, -0.50), Vector3(0.41, 0.72, 0.45),
				FLAKE, 11, -0.12, -0.21, 0.0, 0.24)
	_models[id] = _lighting.finish(b, _fragments, 0.084, Light.COMBAT + id)
	return _models[id]
