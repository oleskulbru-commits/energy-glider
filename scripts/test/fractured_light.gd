extends Resource

## Linear transfer for generated surfaces. Repeated models carry their own
## square-root encoded transfer in CUSTOM0. Neither representation stores sun.
const Builder := preload("res://scripts/test/badlands_rock_mesh.gd")
const SIDE := 33
const PATH := "res://resources/meshes/fractured_wasteland/lighting.res"
const COMBAT := 4
const GRAVEL := 8
const DEEP := 9

@export_storage var plates: PackedVector4Array
@export_storage var formations: PackedVector4Array
@export_storage var chips: Array[PackedByteArray] = []
@export_storage var cover: Array[PackedByteArray] = []


## Same linear skylight, iron-rich bank and depth falloff as fractured_light.gdshaderinc.
## The moving receiver faces the lit rock, so apply its colour to the underside.
func reflected_light(clearance: float, bank: Vector2) -> Vector3:
	var cap := 1.0 - smoothstep(1.0, 16.0, clearance)
	var sky := Vector3(0.36, 0.61, 1.0) * 0.34
	var open := sky * plates[0].x * cap
	if bank.x <= 0.0:
		return open
	var depth := bank.y
	var edge := smoothstep(0.0, 0.87, bank.x)
	var profile := plates[2].lerp(plates[3], smoothstep(0.0, 3.0, depth))
	var rust := Vector3(1.48, 0.365, 0.127) * profile.z
	var reflected := (sky * profile.x + rust) * profile.w * exp(-0.082 * depth)
	return open.lerp(reflected, edge)


func finish(builder: Builder, material: Material, error_m: float, id: int) -> ArrayMesh:
	# The offline exporter builds the kit without configuring its materials.
	if chips.is_empty():
		return builder.finish(material, error_m)
	builder.prepare_surface(error_m)
	if chips[id].size() == builder._surface[Mesh.ARRAY_VERTEX].size() * 4:
		builder._surface[Mesh.ARRAY_CUSTOM0] = chips[id]
	else:
		push_error("Rebake Fractured Wasteland rock %d after changing topology" % id)
	return builder.upload(material)


func shade_cap(points: PackedVector3Array, uv: PackedVector2Array, hub: int,
		first: int, placement: Transform3D, teeth: bool) -> void:
	# Only the inner cap uses world projection with an unused U. Store
	# occlusion as negative U there, leaving perimeter metres untouched.
	var mask := cover[int(teeth)]
	var local := placement.affine_inverse()
	for i in range(first - 1, points.size()):
		var index := hub if i < first else i
		var p := local * points[index]
		var r := maxf(absf(p.x), absf(p.z))
		if r >= 1.6:
			continue
		var x := roundi((p.x + 1.6) * (SIDE - 1) / 3.2)
		var z := roundi((p.z + 1.6) * (SIDE - 1) / 3.2)
		uv[index].x = -mask[z * SIDE + x] / 255.0 * (1.0 - smoothstep(1.12, 1.6, r))
