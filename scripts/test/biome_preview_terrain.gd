extends TerrainManager

const BiomeRoute := preload("res://scripts/game/biome_route.gd")
const Band := preload("res://scripts/terrain/campaign_band.gd")

## Assigned by the route browser or campaign before entering the tree.
## The standalone F6 courses retain their original layouts.
var world_stretch: BiomeRoute.Stretch
var campaign_band: Band


func _ready() -> void:
	if campaign_band == null:
		super._ready()
		return
	# The campaign owns the session, streaming window, horizon and terrain
	# group. Mounted generators provide only local geometry and samplers.
	set_process(false)
	_prewarm_height_cache()
	_height_sampler.campaign_band = campaign_band
	if stream_chunks:
		stream_chunks = false
		_request_initial_chunks()


func _get_track_position() -> Vector3:
	if campaign_band:
		return get_parent()._get_track_position() - position
	return super._get_track_position()


func layout_seed() -> int:
	return world_stretch.seed_value if world_stretch else world_seed


func preview_offsets() -> Array[float]:
	if world_stretch:
		return world_stretch.tower_offsets()
	return LevelRun.tower_x_offsets_from_origin().slice(0, 8)


## Common F6 terrain. With no height override this streams the campaign dunes.
func _apply_session_seed() -> void:
	# Use the inspector seed without opening or saving the campaign session.
	pass


func course_ready() -> bool:
	return _pending_chunks.is_empty() and spawn_progress() >= 1.0 and (not _skyline or _skyline.settled())
