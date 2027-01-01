extends Resource
## Immutable Blender corner data, shared by the terrain jobs. Positions and
## UVs are in metres. Indices use the clockwise winding of Godot surfaces.
@export var modules: Dictionary[StringName, Array] = {}
