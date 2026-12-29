extends SceneTree

## Rebuild with --headless --script res://scripts/tools/bake_glider_low_beam.gd
## Match the spotlight's half-angle and downward aim in the glider skin.
const OUTPUT := "res://assets/vfx/glider/low_beam.res"
const SIZE := 768
const EXTENT := tan(deg_to_rad(50.0))
const AIM := tan(deg_to_rad(7.7))
const REACH_SCALE := 3.0
const CORE := Color("209cff")
const FRINGE := Color("323fff")


func _initialize() -> void:
	var mask := Image.create(SIZE, SIZE, false, Image.FORMAT_RGB8)
	for y in SIZE:
		var down := (2.0 * (y + 0.5) / SIZE - 1.0) * EXTENT + AIM
		if down < 0.0 or down > 0.9:
			continue
		for x in SIZE:
			var side := (2.0 * (x + 0.5) / SIZE - 1.0) * EXTENT
			var intensity := _profile(side, down)
			# Tint the reflector pattern by intensity so the fringe follows each lobe.
			var tint := FRINGE.lerp(CORE, smoothstep(0.04, 0.70, intensity))
			mask.set_pixel(x, y, (tint.srgb_to_linear() * intensity).linear_to_srgb())
	var texture := ImageTexture.create_from_image(mask)
	var error := ResourceSaver.save(texture, OUTPUT, ResourceSaver.FLAG_COMPRESS)
	if error != OK:
		push_error("Cannot save %s (%s)" % [OUTPUT, error_string(error)])
		quit(1)
		return
	quit()


func _profile(x: float, down: float) -> float:
	var side := absf(x)
	# Lift the right shoulder slightly, keeping both sides below the horizon.
	var cutoff := 0.052 - 0.025 * smoothstep(-0.08, 0.10, x) + 0.045 * side * side
	# At triple the distance, level ground is at one third the downward slope.
	# Extend only the cutoff so the nearby reflector pattern stays in place.
	var edge := smoothstep(cutoff - 0.013, cutoff + 0.016, down * REACH_SCALE)
	var wing := 1.0 - smoothstep(0.64, 1.13, side)
	# Two overlapping reflector lobes and a broad shelf below the stepped cutoff.
	var key := Vector2((side - 0.17) / 0.145, (down - cutoff - 0.041) / 0.063)
	var shelf := Vector2(side / 0.75, (down - cutoff - 0.036) / 0.119)
	var light := 0.59 * exp(-key.length_squared()) + 0.35 * exp(-shelf.length_squared())
	var pool := Vector2((side - 0.29) / 0.50, (down - 0.195) / 0.22)
	light += 0.13 * exp(-pool.length_squared())
	var skirt := Vector2((side - 0.48) / 0.34, (down - 0.32 + 0.13 * side) / 0.065)
	light += 0.13 * exp(-skirt.length_squared())
	# The shallow overlapping scallops come from the reflector facets.
	var flute := side * 28.0 + 6.0 * down
	var spread := down + 0.18 * side
	light *= 1.0 + smoothstep(0.025, 0.28, side) * (0.095 * cos(flute) + 0.055 * cos(2.0 * flute))
	light += 0.055 * exp(-pow((spread - 0.35) / 0.033, 2.0))
	light += 0.035 * exp(-pow((spread - 0.47) / 0.049, 2.0))
	return clampf(edge * wing * light, 0.0, 1.0)
