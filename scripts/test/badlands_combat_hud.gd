extends GliderHUD

const Course := preload("res://scripts/test/biome_combat_run.gd")

@export var completion_text := "BADLANDS COMPLETE"

## Only the route towers exist in this sandbox. The normal radar
## predicts bonus towers from the campaign seed even when none were built.
func _bonus_radar_info_for_level(_level: int) -> Dictionary:
	return {}


func _on_boss_spawned(boss: Node) -> void:
	super._on_boss_spawned(boss)
	_refresh_mission()


func _on_boss_despawned() -> void:
	super._on_boss_despawned()
	_refresh_mission()


func _refresh_mission() -> void:
	var boss := _boss_director as BossDirector
	var course := _director as Course
	if course != null and course.course_complete():
		_readouts.set_mission(completion_text, -1)
	elif boss != null and boss.has_living_boss():
		_readouts.set_mission("DEFEAT THE SUN EATER", _director.integrity)
	else:
		super._refresh_mission()
