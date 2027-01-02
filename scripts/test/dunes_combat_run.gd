extends "res://scripts/test/biome_combat_run.gd"

## A fixed-seed Dunes reference with the same shortcuts as the other F6 runs.
const Dunes := preload("res://scripts/test/dunes_combat_terrain.gd")
const SURFACES := ["Blended", "Pure sand", "Weathered"]
var _surface_index := 0
var _base_hint: String


func _boot() -> void:
	_base_hint = tips.text
	_show_surface()
	await super._boot()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.keycode != KEY_V:
		super._unhandled_key_input(event)
		return
	if not _loading and event.pressed and not event.is_echo() and not get_tree().paused:
		_surface_index = (_surface_index + 1) % SURFACES.size()
		_show_surface()
		get_viewport().set_input_as_handled()


func _show_surface() -> void:
	(_terrain as Dunes).set_surface_preview(_surface_index)
	tips.text = "%s     V  Surface · %s" % [_base_hint, SURFACES[_surface_index]]


func _tower_sites() -> Array[Vector2]:
	var sites: Array[Vector2] = []
	for x in (_terrain as Ground).preview_offsets():
		sites.append(Vector2(x, 0.0))
	return sites


func _route_z(_west: float) -> float:
	return 0.0
