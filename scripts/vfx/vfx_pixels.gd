extends RefCounted

## CPU-sized masks use the same spacing as the shader's soft effects.
const SOFT_TEXELS_PER_M := 24.0


static func soft_size(surface_m: Vector2) -> Vector2i:
	return Vector2i((surface_m * SOFT_TEXELS_PER_M).round()).maxi(5)
