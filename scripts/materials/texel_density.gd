extends RefCounted

## Base-level texels per world metre. Use the same grid for all PBR channels.
## Unique UV islands use the surface-area weighted median at gameplay scale.
const WORLD := 25.6
const PROP := WORLD * 2.0
const CHARACTER := PROP * 2.0
const UV_TOLERANCE := 0.15


## Repeats per metre for square, tileable textures only.
static func world_scale(tile: Texture2D) -> float:
	return WORLD / tile.get_width()


## Offline bake size from a measured reference atlas. Keep GPU block alignment.
static func character_atlas(width: int, measured: float, block: int = 16) -> int:
	return maxi(block, roundi(width * CHARACTER / (measured * block)) * block)
