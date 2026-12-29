extends RefCounted

## A pair of offset faults across the basin. The neighbouring blocks share
## a stress direction. One bank buckles, the other subsides into a low bench.
## Generated once for the seed, then read by every chunk worker.
class Fault:
	var strike: Vector2
	var bank: Vector2
	var origin: Vector2
	var phase: float
	var trough: Vector2
	var crest: float

	func _init(rng: RandomNumberGenerator, center: float, side: float, angle: float) -> void:
		origin = Vector2(-center + side * rng.randf_range(165.0, 345.0), 0.0)
		strike = Vector2.DOWN.rotated(angle + rng.randf_range(-0.23, 0.23))
		bank = strike.orthogonal() * (-1.0 if rng.randf() < 0.5 else 1.0)
		phase = rng.randf_range(0.0, TAU)
		crest = side * rng.randf_range(245.0, 390.0)
		trough = origin + strike * crest - bank * 96.0
		trough.x = clampf(trough.x, -center - 338.0, -center + 338.0)

	func offset(p: Vector2) -> float:
		var along := strike.dot(p - origin)
		return bank.dot(p - origin) + 39.0 * sin(along * 0.009 + phase) + 13.0 * sin(along * 0.024 - phase)


var faults: Array[Fault] = []
var _center: float
var _fold_sign: float


func _init(seed_value: int, center: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 1651
	_center = center
	_fold_sign = -1.0 if rng.randf() < 0.5 else 1.0
	var angle := rng.randf_range(-0.58, 0.58)
	for side: float in [-1.0, 1.0]:
		faults.append(Fault.new(rng, center, side, angle))


# Evaluate on the reference terrain AND the rideable rock. A low intact
# shelf must never be mistaken for a hole by the hover or spawn probes.
func fold(x: float, z: float) -> float:
	var dx := x + _center
	var dome := sin(clampf(dx * PI / 575.0, -PI, PI))
	var height := _fold_sign * dome * absf(dome) * 6.5
	if absf(z) > 75.0:
		for fault in faults:
			var delta := Vector2(x, z) - fault.trough
			var r2 := delta.length_squared()
			if r2 < 190.0 * 190.0:
				var subsidence := (1.0 - smoothstep(26.0, 190.0, sqrt(r2))) * smoothstep(75.0, 215.0, absf(z))
				# Inside the basin one fractured shelf has dropped a further
				# step. Carry it through the hover datum as well as the mesh.
				var run := delta.dot(fault.strike)
				var cross_fault := delta.dot(fault.bank) + 8.0 * sin(run * 0.043 + fault.phase)
				var bench := Vector2(cross_fault * 1.4, run * 0.69).length()
				var sunk := 1.0 - smoothstep(30.0, 83.0, bench)
				height = lerpf(height, -16.0 - 10.0 * sunk, subsidence)
	return height


func nearest(p: Vector2) -> Fault:
	return faults[0] if absf(faults[0].offset(p)) < absf(faults[1].offset(p)) else faults[1]


# Displaced banks form a step across the fault. Reduce the height near the
# two navigable routes and fade it completely where the dune cover begins.
func buckle(p: Vector2, clearance: float) -> float:
	var fault := nearest(p)
	var d := fault.offset(p)
	if d <= 0.0 or d >= 176.0:
		return 0.0
	var along := fault.strike.dot(p - fault.origin)
	var crown := 1.0 - smoothstep(15.0, 130.0, absf(along - fault.crest))
	var compression := (1.0 - smoothstep(28.0, 176.0, d)) * smoothstep(0.0, 17.0, d)
	var rise := 19.0 + 6.0 * sin(along * 0.022 + fault.phase) + 17.0 * crown
	return rise * compression * smoothstep(26.0, 100.0, clearance)
