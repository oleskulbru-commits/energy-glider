extends SceneTree

## Offline only. Run --headless --script res://scripts/tools/bake_glider_damage.gd
## after changing the skin's UVs or bind pose. Each mark is anchored in metres.
const Mask := preload("res://scripts/tools/glider_mask.gd")
const OUTPUT := "res://assets/materials/glider_damage/"

# Centre, radii, angle, fraction of health lost when the mark first appears.
# Deck coordinates run from the rear motor (-Z) to the yellow nose (+Z).
const SCORCHES := [
	[Vector2(0.16, -0.57), Vector2(0.12, 0.19), -0.55, 0.0],
	[Vector2(-0.13, 1.20), Vector2(0.11, 0.20), 0.48, 0.13],
	[Vector2(-0.18, -0.38), Vector2(0.14, 0.23), 0.68, 0.29],
	[Vector2(0.25, 0.47), Vector2(0.10, 0.17), -0.40, 0.40],
	[Vector2(0.04, 1.35), Vector2(0.09, 0.19), 0.92, 0.53],
	[Vector2(-0.23, 0.73), Vector2(0.16, 0.20), 0.57, 0.66],
	[Vector2(0.02, -0.69), Vector2(0.14, 0.24), 1.15, 0.78],
]
# Leave the battens intact. One longer rip opens onto the trailing edge.
const TEARS := [
	[Vector2(-0.62, 2.12), Vector2(0.090, 0.060), 0.42, 0.14],
	[Vector2(-0.75, 2.05), Vector2(0.027, 0.020), 0.35, 0.19],
	[Vector2(-0.28, 1.32), Vector2(0.115, 0.050), -0.35, 0.31],
	[Vector2(-0.34, 2.55), Vector2(0.048, 0.043), -0.65, 0.40],
	[Vector2(-0.28, 2.48), Vector2(0.018, 0.016), -0.58, 0.42],
	[Vector2(-0.95, 1.68), Vector2(0.198, 0.092), 0.25, 0.51],
	[Vector2(-0.60, 1.06), Vector2(0.072, 0.035), -0.19, 0.59],
	[Vector2(-0.50, 2.83), Vector2(0.111, 0.048), 0.58, 0.68],
	[Vector2(-0.43, 1.74), Vector2(0.147, 0.068), -0.47, 0.75],
	[Vector2(-0.22, 1.58), Vector2(0.041, 0.035), -0.48, 0.80],
]
# Sleeve, collar and opposite shoulder. The face has its own untouched material.
const STAINS := [
	[Vector2(0.242, 1.49), Vector2(0.085, 0.054), -0.84, 0.11],
	[Vector2(-0.305, 1.47), Vector2(0.080, 0.043), 0.36, 0.35],
	[Vector2(0.075, 1.578), Vector2(0.067, 0.057), -0.47, 0.53],
	[Vector2(0.405, 1.45), Vector2(0.049, 0.054), 0.31, 0.64],
	[Vector2(-0.17, 1.528), Vector2(0.088, 0.075), 0.73, 0.77],
]

var _noise := FastNoiseLite.new()


func _initialize() -> void:
	_noise.seed = 1627
	_noise.frequency = 1.0
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	for part: String in ["gliderboard", "body", "solar_panel"]:
		var mesh := load("res://resources/meshes/glider_skin/%s.res" % part) as ArrayMesh
		var image := Image.create(512, 512, false, Image.FORMAT_RGBA8)
		Mask.paint(image, mesh, _sample.bind(part))
		image.fix_alpha_edges()
		image.convert(Image.FORMAT_RGB8)
		image.generate_mipmaps()
		var path := OUTPUT + part + ".res"
		var err := ResourceSaver.save(ImageTexture.create_from_image(image), path, ResourceSaver.FLAG_COMPRESS)
		if err != OK:
			push_error("Cannot bake %s: %s" % [path, error_string(err)])
			quit(1)
			return
		print("Baked ", path)
	quit()


func _sample(p: Vector3, _frame: Basis, _uv: Vector2, part: String) -> Color:
	var point := Vector2(p.x, p.z if part == "gliderboard" else p.y)
	var marks := SCORCHES if part == "gliderboard" else (TEARS if part == "solar_panel" else STAINS)
	var best := Color.BLACK
	for mark in marks:
		var offset := point - Vector2(mark[0])
		var size: Vector2 = mark[1]
		if offset.length_squared() > 4.0 * size.length_squared():
			continue
		var q := offset.rotated(-mark[2]) / size
		if q.length_squared() > 4.0:
			continue
		var rough := _noise.get_noise_3dv(p * 20.0)
		var grain := _noise.get_noise_3dv(p * 95.0)
		var d := q.length() + 0.53 * rough + 0.38 * grain
		var cover: float
		var detail: float
		match part:
			"solar_panel":
				# A ragged puncture with a narrow split running out along the foil.
				var split := 0.52 * absf(q.x) + 5.0 * absf(q.y + 0.17 * rough)
				d = minf(d, split + 0.21 * grain)
				cover = 1.0 - smoothstep(1.02, 1.36, d)
				detail = 1.0 - smoothstep(0.63, 0.99, d)
			"gliderboard":
				# A charred strike with parallel nicks exposing the metal below.
				var groove := q.x + 0.25 * rough + 0.10 * grain
				var cuts := minf(absf(groove), absf(groove - 0.34 - 0.10 * q.y) * 1.8)
				var gouge := (1.0 - smoothstep(0.02, 0.108, cuts)) * (1.0 - smoothstep(0.24, 1.25, d))
				var chips := smoothstep(0.18, 0.51, grain + 0.25 * rough)
				cover = maxf(gouge, 1.0 - smoothstep(0.44, 1.42, d))
				detail = maxf(gouge, chips * 0.66) * (0.36 + 0.32 * grain)
			_:
				# Absorbed centre, dry feathered edge, isolated dark flecks.
				var flecks := smoothstep(0.34, 0.52, grain) * (1.0 - smoothstep(1.0, 1.91, d))
				cover = maxf(flecks, 1.0 - smoothstep(0.48, 1.18, d - 0.46 * rough + grain))
				detail = 0.5 + 0.46 * rough
		if cover > best.r:
			# Premultiply onset so mip filtering can't bring distant marks in early.
			var onset := float(mark[3]) + 0.045 * maxf(0.0, d)
			best = Color(cover, detail, cover * onset, 1.0)
	return best
