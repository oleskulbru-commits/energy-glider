extends Resource

## All LODs index the same corners. Footprints are in model metres, with
## the same local axes as the three sectors of reflected lake-bed light.
const PATH := "res://resources/meshes/salt_flats/lighting.res"
const Contacts := preload("res://scripts/test/rock_contacts.gd")
const Builder := preload("res://scripts/test/badlands_rock_mesh.gd")
const Field := preload("res://scripts/test/salt_flats_height.gd")
const Indirect := preload("res://scripts/world/waterworks_indirect.gd")
# Leave room above 1.0 for the brighter regional tints.
const RGB_SCALE := 160.0
const SECTORS := [Vector3(0, 0, 1), Vector3(-0.8660254, 0, -0.5), Vector3(0.8660254, 0, -0.5)]

@export_storage var transfer: Array[PackedByteArray] = []
@export_storage var boxes: Array[AABB] = []
@export_storage var cover: Array[PackedByteArray] = []


func finish(model: Builder, material: Material, error_m: float, kind: int) -> ArrayMesh:
	model.prepare_surface(error_m)
	if transfer[kind].size() == model._surface[Mesh.ARRAY_VERTEX].size() * 4:
		model._surface[Mesh.ARRAY_CUSTOM0] = transfer[kind]
	else:
		push_error("Rebake the Salt Flats after changing formation %d" % kind)
	return model.upload(material)


# One continuous coordinate along sand, ochre mud, white crust, shallow
# brine and deep water. Use the same broad sediment masks as the ground.
static func bed(p: Vector3, soil: Color, pool: float) -> float:
	var crust := smoothstep(0.12, 0.82, soil.g + 0.21 - 1.09 * soil.b)
	var mud := smoothstep(0.0, 0.38, soil.g) * (1.0 - smoothstep(0.70, 0.96, soil.b))
	var dry := soil.r * lerpf(mud, 2.0, crust)
	var depth := smoothstep(0.21, 0.41, Field.FLOOR_M - p.y)
	return lerpf(dry, 3.0 + depth, smoothstep(0.28, 0.66, pool))


static func pigment(tone: float) -> Vector3:
	var lo := mini(int(tone), 3)
	return Indirect.BEDS[lo].lerp(Indirect.BEDS[lo + 1], tone - lo)


# Store linear RGB after the mineral mix. Interpolating a material index
# between red sand and brine would produce a white stripe at the shoreline.
static func bake_grid(vertices: PackedVector3Array, soil: PackedColorArray,
		water: PackedVector2Array, drifts: PackedVector2Array, tints: PackedVector3Array) -> PackedByteArray:
	var grid := PackedByteArray()
	grid.resize(vertices.size() * 3)
	for i in vertices.size():
		if soil[i].r <= 0.0:
			continue
		var tone := bed(vertices[i], soil[i], water[i].x)
		var exposure := soil[i].r * (1.0 - 0.82 * drifts[i].y)
		var rgb := pigment(tone) * tints[i % tints.size()] * (RGB_SCALE * exposure)
		grid[i * 3] = roundi(rgb.x)
		grid[i * 3 + 1] = roundi(rgb.y)
		grid[i * 3 + 2] = roundi(rgb.z)
	return grid


static func _rgb(grid: PackedByteArray, i: int) -> Vector3:
	return Vector3(grid[3 * i], grid[3 * i + 1], grid[3 * i + 2])


# Follow the same cell diagonal as the visible terrain and collision.
static func sample_grid(grid: PackedByteArray, local: Vector2) -> Vector3:
	var side := roundi(sqrt(grid.size() / 3.0))
	var p := local * ((side - 1) / ChunkBuilder.CHUNK_SIZE)
	var col := clampi(floori(p.x), 0, side - 2)
	var row := clampi(floori(p.y), 0, side - 2)
	var i := row * side + col
	var u := p.x - col
	var v := p.y - row
	var right := _rgb(grid, i + 1)
	var down := _rgb(grid, i + side)
	if u + v <= 1.0:
		return (_rgb(grid, i) * (1.0 - u - v) + right * u + down * v) / RGB_SCALE
	return (_rgb(grid, i + side + 1) * (u + v - 1.0) + right * (1.0 - v) + down * (1.0 - u)) / RGB_SCALE


static func sample(field: Field, p: Vector3) -> float:
	p.y = field.graded_height(p.x, p.z)
	var soil := field.deposits(p.x, p.z)
	return bed(p, soil, field.surface_at(p, soil).x)


static func sectors(field: Field, pose: Transform3D, radius: Vector3) -> Vector3:
	var result := Vector3.ZERO
	for i in 3:
		result[i] = sample(field, pose * (SECTORS[i] * radius))
	return result


# Reuse the already sampled 4 m lattice for fragments. Only the larger
# formations need directional samples and a shadow on the receiving bed.
func prepare(groups: Dictionary, field: Field, vertices: PackedVector3Array,
		soil: PackedColorArray, water: PackedVector2Array, drifts: PackedVector2Array) -> void:
	if groups.is_empty():
		return
	var grid := Contacts.new(vertices)
	for kind: int in groups:
		var poses: Array[Transform3D] = groups[kind]
		var box := boxes[kind]
		var probes := PackedColorArray()
		var large := box.size.y > 1.0
		if large:
			grid.stamp(poses, box, cover[kind], 0)
		for pose in poses:
			var tint: Vector3
			if large:
				tint = sectors(field, pose, box.size * 0.5)
			else:
				var offset := (pose.origin - grid.origin) * grid.scale
				var col := roundi(offset.x)
				var row := roundi(offset.z)
				if col < 0 or col > grid.last or row < 0 or row > grid.last:
					tint = Vector3.ONE * sample(field, pose.origin)
				else:
					var i := row * (grid.last + 1) + col
					tint = Vector3.ONE * bed(vertices[i], soil[i], water[i].x)
			# Stay within the normalised range of instance colour data.
			probes.append(Color(tint.x * 0.25, tint.y * 0.25, tint.z * 0.25))
		groups[kind] = { "poses": poses, "probes": probes }
	for i in drifts.size():
		drifts[i].y = grid.contacts[4 * i] / 255.0
