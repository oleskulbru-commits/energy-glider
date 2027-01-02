extends SceneTree

## Rebuild with --headless --script res://scripts/tools/bake_lens_mask.gd.
## Linear coverage data. R = loose fines, G = streaks, B = brine, A = smudges.
const OUTPUT := "res://assets/materials/vfx/lens_mask.res"
const SIZE := Vector2i(1024, 576)

var _rng := RandomNumberGenerator.new()
var _image := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)


func _initialize() -> void:
	_rng.seed = 94417
	# Each channel is independent data, including RGB at zero alpha.
	_image.fill(Color(0, 0, 0, 0))
	# Dust gathers in patches. Leave room between them for clean glass.
	for i in 310:
		var center := _point()
		var spread := _rng.randf_range(4.0, 44.0)
		for j in _rng.randi_range(7, 46):
			var p := center + Vector2(_rng.randfn(), _rng.randfn()) * spread
			var width := 0.65 + 2.9 * pow(_rng.randf(), 5.0)
			_dab(p, width, 0, _rng.randf_range(0.12, 0.96))
		_dab(center, spread, 3, _rng.randf_range(0.06, 0.44))
	# Fine nicks and groups of parallel hairline scratches along a wiping arc.
	for i in 97:
		var start := _point()
		var heading := _rng.randf() * TAU
		var turn := _rng.randf_range(-0.008, 0.008)
		var length := _rng.randi_range(8, 84)
		for j in _rng.randi_range(1, 5):
			var p := start + Vector2(_rng.randfn(), _rng.randfn()) * 3.0
			var intensity := _rng.randf_range(0.06, 0.46)
			for k in length:
				p += Vector2.from_angle(heading + turn * k)
				_dab(p, 1.2, 1, intensity * sin(PI * k / length))
	for i in 93:
		var center := _point()
		_dab(center, _rng.randf_range(2.2, 9.0), 2, _rng.randf_range(0.45, 1.0))
		for j in 9:
			_dab(center + 13.0 * Vector2(_rng.randfn(), _rng.randfn()), 1.7, 2, 0.65)
	var error := ResourceSaver.save(ImageTexture.create_from_image(_image), OUTPUT, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error(error_string(error))
	quit(error)


func _point() -> Vector2:
	return Vector2(_rng.randf() * SIZE.x, _rng.randf() * SIZE.y)


func _dab(center: Vector2, radius: float, channel: int, strength: float) -> void:
	var extent := ceili(radius)
	for y in range(int(center.y) - extent, int(center.y) + extent + 1):
		for x in range(int(center.x) - extent, int(center.x) + extent + 1):
			var offset := (Vector2(x, y) - center) / radius
			var r := offset.length_squared()
			if r >= 1.0:
				continue
			var falloff := 1.0 - r
			if channel == 2:
				# Lit upper lip and thin mineral rim around the drying drop.
				falloff *= 0.24 + smoothstep(0.14, 0.60, r) * (1.3 - offset.y)
			var p := Vector2i(posmod(x, SIZE.x), posmod(y, SIZE.y))
			var mask := _image.get_pixelv(p)
			mask[channel] = maxf(mask[channel], strength * falloff)
			_image.set_pixelv(p, mask)
