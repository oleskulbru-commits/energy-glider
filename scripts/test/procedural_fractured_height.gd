extends "res://scripts/test/fractured_wasteland_height.gd"

const Plan := preload("res://scripts/test/procedural_fractured_plan.gd")
var plan: Plan


func badlands_weight(x: float, z: float) -> float:
	var flank := smoothstep(234.0, 420.0, absf(z))
	# The fault belt bends across the landscape. Keep the dune tongues
	# clear of the outermost jump, then let them reach into the flanks.
	var drift := sin(z * 0.004 + float(world_seed % 47) * 0.31)
	var bend := signf(x - MIDDLE_X) * drift * flank * 164.0
	bend += _shelf.get_noise_2d(x * 0.52, z * 1.4) * lerpf(30.0, 234.0, flank)
	bend += _erosion.get_noise_2d(x, z) * (9.0 + 50.0 * flank)
	var d := absf(x - MIDDLE_X)
	var extent := plan.forks[0 if x > MIDDLE_X else 1].extent
	bend += (546.0 - extent) * smoothstep(160.0, 394.0, d)
	# Ease out the variation before the outermost generated chunks.
	return 1.0 - smoothstep(393.0, 814.0, d + bend * (1.0 - smoothstep(672.0, 814.0, d)))


func sheet(x: float, z: float) -> float:
	# Gentle folds keep the broad triangles within hover range of the lip
	# estimate across an entire landing.
	var phase := float(world_seed % 37) * 0.17
	return plan.geology.fold(x, z) + 12.0 + 3.4 * sin(x * 0.006 + phase) + 3.1 * sin(z * 0.008 - phase)


func crust_height(_z: float, bed: float, weight: float) -> float:
	return bed + smoothstep(0.45, 0.88, weight) * 0.85


func excavation(point: Vector3, weight: float) -> float:
	# Leave the shoulders buried and the central tower on bedrock.
	var cut := smoothstep(0.70, 0.87, weight)
	cut *= smoothstep(24.0, 40.0, Vector2(point.x, point.z).distance_to(TOWER_BASE))
	if cut > 0.0 and absf(point.z) < 300.0:
		# Fill the seams where the outer landing sinks into the dunes.
		# Otherwise a shallow dip here can register as another chasm.
		var shore := plan.forks[0 if point.x > MIDDLE_X else 1].extent
		# Break up the buried boundary away from the two landing lanes.
		var distance := absf(point.x - MIDDLE_X)
		if absf(distance - shore) < 63.0:
			var margin := minf(absf(point.z - plan.route_z(-point.x)), absf(point.z - plan.route_z(-point.x, true)))
			var tongue := _shelf.get_noise_2d(point.x, point.z * 2.7) * 35.0
			tongue += _erosion.get_noise_2d(point.x, point.z) * 10.0
			shore += smoothstep(22.0, 56.0, margin) * tongue
		var sand := smoothstep(shore - 16.0, shore, distance)
		cut *= 1.0 - sand * (1.0 - smoothstep(250.0, 300.0, absf(point.z)))
	return CHASM_DEPTH * cut


func _approach_dune(x: float, z: float) -> float:
	return _dunes.sample_height(x, _wash_z(z))


func _terrain_height(x: float, z: float) -> float:
	var weight := badlands_weight(x, z)
	if weight <= 0.0:
		return _approach_dune(x, z)
	var bed := sheet(x, z)
	# The campaign spine sits exactly at the fully blended endpoint.
	# Skip the dune noise when its contribution is zero.
	if weight >= 0.48:
		return bed
	return lerpf(_approach_dune(x, z), bed, smoothstep(0.0, 0.48, weight))
