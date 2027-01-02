extends Resource

## Indexed like badlands_mesa_rocks.MODELS. Only vertex attributes are
## replaced. The detailed mesh, two LODs and physics all keep their indices.
const Contacts := preload("res://scripts/test/rock_contacts.gd")
const SIDE := Contacts.SIDE
@export_storage var attributes: Array[PackedByteArray]
@export_storage var coverage: Array[PackedByteArray]
@export_storage var folded: Dictionary[int, PackedByteArray]
@export_storage var bounds: Array[AABB]
@export_storage var courses: Array[PackedColorArray]


func lit_mesh(source: ArrayMesh, id: int) -> ArrayMesh:
	var surfaces := source._get_surfaces()
	var surface: Dictionary = surfaces[0]
	var stride := 8 if folded.has(id) else 4
	if attributes[id].size() != surface.attribute_data.size() + stride * surface.vertex_count:
		push_error("Rebake lighting for " + source.resource_path)
		return source.duplicate() as ArrayMesh
	surface.attribute_data = attributes[id]
	surface.format |= Mesh.ARRAY_FORMAT_CUSTOM0
	if folded.has(id):
		surface.format |= Mesh.ARRAY_FORMAT_CUSTOM1
	var mesh := ArrayMesh.new()
	mesh._set_surfaces(surfaces)
	return mesh
