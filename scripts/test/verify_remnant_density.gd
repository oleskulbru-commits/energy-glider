extends SceneTree

## Area coverage on generated meshes, including a skewed fracture and
## sloping ground. Run with --headless --script scripts/test/verify_remnant_density.gd.
const Preview := preload("res://scripts/test/terraforming/preview.gd")
const Site := preload("res://scripts/test/terraforming/site.gd")
const Surface := preload("res://scripts/test/terraforming/waterworks.gd")
const Kit := preload("res://scripts/test/terraforming/kit.gd")
const Density := Site.Density


func _initialize() -> void:
	var failed := not _check_ground_contacts()
	if not _check_cable():
		failed = true
	for family in Preview.BUILDERS.size():
		for style in 3:
			var site := Site.new(style, 2873)
			site.bed.source = func(x: float, z: float) -> float: return 0.35*sin(x*0.3)+0.24*cos(z*0.17)
			if family == Site.UTILITY:
				site.anchors = PackedVector3Array([Vector3(-12,-4,0.5),Vector3(12,-6,-1)])
			Preview.BUILDERS[family].new().build(site)
			var label: String = Preview.VARIATIONS[family][style]
			if site.failures.is_empty():
				push_error("Missing failure location on " + label)
				failed = true
			if family == Site.SALT and not _check_ponds(site, label):
				failed = true
			for title in site.parts:
				if title != Site.SAND and not _measure(site.parts[title], title, label):
					failed = true
	quit(1 if failed else 0)


func _check_cable() -> bool:
	var kit := Kit.new()
	kit.cable(Vector3.ZERO, Vector3(8, -1, 12), 3.4, 0.11)
	var moving := false
	# Collars are the two end rings. The cap shares the last ring's centre.
	for i in kit.vertices.size():
		var weight := 1.0 - kit.colors[i].a
		var p := kit.vertices[i]
		if p.length() < 0.12 or p.distance_to(Vector3(8, -1, 12)) < 0.12:
			if not is_zero_approx(weight):
				push_error("Cable motion detached a collar")
				return false
		moving = moving or weight > 0.5
	if not moving:
		push_error("No wind weights in cable")
	return moving


func _check_ponds(site: Site, label: String) -> bool:
	var levels := {}
	for tag: Vector2 in site.parts[Site.MINERALS][Mesh.ARRAY_TEX_UV2]:
		if tag.x >= 2.5:
			if tag.x < Surface.PAN or tag.x > Surface.PAN + 0.361:
				push_error("Invalid brine level on " + label)
				return false
			levels[tag.x] = true
	if levels.size() < 2:
		push_error("Expected distinct brine levels on " + label)
		return false
	return true


func _measure(part: Array, title: String, label: String) -> bool:
	var points: PackedVector3Array = part[Mesh.ARRAY_VERTEX]
	var coords: PackedVector2Array = part[Mesh.ARRAY_TEX_UV2 if title == Site.GLASS else Mesh.ARRAY_TEX_UV]
	var tags: PackedVector2Array = part[Mesh.ARRAY_TEX_UV2]
	var ids: PackedInt32Array = part[Mesh.ARRAY_INDEX]
	var total := Vector4.ZERO
	var valid := Vector4.ZERO
	var mapped := Vector4.ZERO
	for i in range(0,ids.size(),3):
		var a := ids[i]
		var b := ids[i+1]
		var c := ids[i+2]
		var normal := (points[b]-points[a]).cross(points[c]-points[a])
		var area := normal.length()
		if area < 1e-7:
			continue
		var uv_area := absf((coords[b]-coords[a]).cross(coords[c]-coords[a]))
		var kind := 0 if title == Site.GLASS else roundi(tags[a].x)
		if title == Site.MINERALS and kind == Surface.CRUST:
			# Same nearest axial or diagonal plane as shelf_metres().
			var f := normal.abs()
			var diagonal := (f.x + f.y + f.z - f[f.min_axis_index()]) * sqrt(0.5)
			uv_area = maxf(f[f.max_axis_index()], diagonal)
		total[kind] += area
		mapped[kind] += uv_area
		if absf(sqrt(uv_area/area) - 1.0) <= Density.UV_TOLERANCE:
			valid[kind] += area
	var passed := true
	for k in 4:
		if total[k] < 0.01:
			continue
		var world := k != Surface.CAST if title == Site.MINERALS else k == Kit.WOOD or k == Kit.STONE
		var target := Density.WORLD if world else Density.PROP
		var scale := sqrt(mapped[k]/total[k])
		var coverage := valid[k]/total[k]
		print("%s / %s %d   %.2f texels/m   %.2f%% within tolerance" % [
				label, title, k, target*scale, coverage*100])
		if coverage < 0.98 or absf(scale - 1.0) > 0.05:
			push_error("Check metre mapping on %s / %s %d" % [label, title, k])
			passed = false
	return passed


# Regression cases for overlapping banks and deposits on a rotated gate.
func _check_ground_contacts() -> bool:
	var site := Site.new(1, 2873)
	var bed := site.bed
	bed.frame = Transform3D(Basis(Vector3.UP,PI/2),Vector3(244,8,21))
	bed.source = func(x: float, z: float) -> float: return 8.0 + (x-244)*0.07 + z*0.03
	bed._rng.seed = 291
	bed.bank(Vector3.ZERO, Vector3.RIGHT, 19, 10, 1.4)
	bed.bank(Vector3.BACK, Vector3.BACK, 18, 12, 1.5)
	var bank := bed.arrays()
	var points: PackedVector3Array = bank[Mesh.ARRAY_VERTEX]
	var occupied := {}
	var peak := 0.0
	for p in points:
		var at := Vector2(p.x,p.z)
		if occupied.has(at):
			push_error("Overlapping sand surfaces at %s" % at)
			return false
		occupied[at] = true
		peak = maxf(peak,p.y-bed.height(p.x,p.z))
	if peak < 1.15 or peak > 1.65:
		push_error("Unexpected merged bank height %f" % peak)
		return false
	var works := preload("res://scripts/test/terraforming/evaporation_fields.gd").new()
	works.begin(site, 993)
	var base := works.ground(22.0,39.0)
	works.place(Transform3D(Basis(Vector3.UP,0.14),base))
	var socket := Vector3(5.2,0.9,2.83)
	var at_site := works.transform * socket
	works._bloom(socket,1.58)
	var floor_y := bed.height(at_site.x,at_site.z)
	var embed := floor_y - works.stone.vertices[0].y
	if embed <= 0.0 or embed > 0.3:
		push_error("Salt crust missed its footing by %f m" % embed)
		return false
	return true
