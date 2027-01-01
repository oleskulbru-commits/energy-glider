extends Resource

## Shared by all visits. Indices match the Canyons rock kit. The transfer
## follows the original vertex order, the contact grids use local XZ.
const Contacts := preload("res://scripts/test/rock_contacts.gd")
const SIDE := Contacts.SIDE
const Rocks := preload("res://scripts/test/canyons_rocks.gd")
@export_storage var transfer: Array[PackedByteArray]
@export_storage var coverage: Array[PackedByteArray]
@export_storage var bounds: Array[AABB]
@export_storage var talus: PackedByteArray


## Terrain worker only. Project the grid using each instance's exact
## transform before uploading the wash. No per-frame work or extra meshes.
func stamp(arrays: Array, formations: Dictionary) -> void:
	var field := Contacts.new(arrays[Mesh.ARRAY_VERTEX])
	if arrays[Mesh.ARRAY_TEX_UV2] != null:
		field.lanes = arrays[Mesh.ARRAY_TEX_UV2]
		if arrays[Mesh.ARRAY_TEX_UV] != null:
			field.grade = arrays[Mesh.ARRAY_TEX_UV]
	for id: int in formations:
		if id >= Rocks.ROOF or not Rocks.is_large(id):
			continue
		# Separate collidable rocks, decorative cliffs and rockfalls so
		# their contact shade can follow their visibility ranges.
		var channel := 0 if id < Rocks.FIRST else (1 if id < Rocks.SLIDE else 2)
		field.stamp(formations[id], bounds[id], coverage[id], channel, 58.0)
	arrays[Mesh.ARRAY_CUSTOM0] = field.contacts
