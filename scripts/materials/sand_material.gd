@tool
class_name SandMaterial
extends StandardMaterial3D

const Density := preload("res://scripts/materials/texel_density.gd")
const ROVER_TINT := Color(0.93, 0.91, 0.83)

## World meters per texture repeat (larger = bigger tiles, fewer repeats).
## Changing this updates UV1 scale; editing UV1 directly in the inspector is also supported.
@export_range(1.0, 64.0, 0.5, "or_greater")
var texture_world_scale: float = 128.0 / Density.WORLD:
	set(value):
		texture_world_scale = maxf(value, 0.001)
		_sync_uv_from_world_scale()

## Normal map intensity (0 = flat, 1 = full strength).
@export_range(0.0, 4.0, 0.05, "or_greater")
var normal_strength: float = 1.0:
	set(value):
		normal_strength = maxf(value, 0.0)
		normal_scale = normal_strength


## Shared by the terrain and settled dust. Blend in the material's color space
## before the shader converts the tint to linear light.
static func dune_tint(source: StandardMaterial3D) -> Color:
	return ROVER_TINT.lerp(source.albedo_color, 0.5)


func _notification(what: int) -> void:
	if what == NOTIFICATION_POSTINITIALIZE:
		_sync_uv_from_world_scale()
		normal_scale = normal_strength


func _sync_uv_from_world_scale() -> void:
	# World triplanar projection bypasses the chunk mesh's UV coordinates.
	uv1_scale = Vector3.ONE / texture_world_scale
