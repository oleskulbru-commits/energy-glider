extends Resource

## Project the solid stack's sky occlusion independently of the decorative
## faces. Both sides of a tile boundary see the same pillars, even at low LOD.
const Light := preload("res://scripts/test/canyons_light.gd")
const Plan := Light.Plan
const RADIUS := 32.0
const EXTENT := 3.5 # In foot radii.
const SHORT := 2.5 # Height relative to radius.
const TALL := 6.25
@export_storage var short_cover: PackedByteArray
@export_storage var tall_cover: PackedByteArray


# The rock kit owns RGB. Put core shelter in the spare alpha byte, separate
# from the bridges' roof coverage and the shorter-lived cliff details.
func stamp(arrays: Array, plan: Plan) -> void:
	var slot := plan.interior_slots.z
	var start := plan.region_edges[slot]
	var end := plan.region_edges[slot + 1]
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if start >= end or -points[0].x < start or -points[-1].x >= end:
		return
	var contacts: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM0]
	var side := roundi(sqrt(points.size()))
	for col in side:
		var run := plan.reach_at(-points[col].x) as Plan.SpireRun
		if not run:
			continue
		for i in range(col, points.size(), side):
			if points[i].y < 48.0:
				contacts[i * 4 + 3] = roundi(255.0 * shelter(run, points[i]))


func shelter(run: Plan.SpireRun, point: Vector3) -> float:
	if point.y >= 48.0:
		return 0.0
	var sky := 1.0
	for stack in run.pillars:
		var radius := stack.z * EXTENT
		var x := point.x + stack.x
		var z := point.z - stack.y
		var edge := maxf(absf(x), absf(z))
		if edge >= radius:
			continue
		var short := Light.sample_grid(short_cover, x / radius, z / radius)
		var tall := Light.sample_grid(tall_cover, x / radius, z / radius)
		var height := clampf(inverse_lerp(SHORT, TALL, stack.w / stack.z), 0.0, 1.0)
		# Overlap the shade in a gate without summing it to black.
		sky *= 1.0 - lerpf(short, tall, height) * (1.0 - smoothstep(0.72, 1.0, edge / radius))
	return (1.0 - sky) * (1.0 - smoothstep(14.0, 48.0, point.y))
