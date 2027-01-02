extends "res://scripts/test/biome_combat_run.gd"

const Terrain := preload("res://scripts/test/badlands_combat_terrain.gd")
@onready var terrain: Terrain = $"../TerrainManager"
var _region := -1


func _process(delta: float) -> void:
	super._process(delta)
	if _loading or not startup_complete or terrain.world_stretch:
		return
	var position_3d := _rig.get_tracking_position()
	var region := terrain.course.region_at(Vector2(position_3d.x, position_3d.z))
	if region != _region:
		_region = region
		tips.text = "%s   ·   1–8  Towers      R  Retry      L  Add weapons      H  Hide" % Terrain.Field.REGION_NAMES[region]


func _tower_sites() -> Array[Vector2]:
	return terrain.course.towers


func _route_z(west: float) -> float:
	return terrain.course.routes.offset(west)
