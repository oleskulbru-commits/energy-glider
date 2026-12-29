extends Node

## F6 only. Find the crossings in real campaign plans and reuse the main
## scene, including its terrain streaming, glider physics and chase camera.
const Main := preload("res://scenes/main.tscn")
const Campaign := preload("res://resources/campaign_biomes.tres")
const Preview := preload("res://scripts/test/campaign_preview.gd")
const Style := preload("res://scripts/ui/menu_style.gd")
const Hud := preload("res://scripts/ui/flight_hud_style.gd")
const NAMES := ["Dunes", "Badlands", "Canyons", "Salt Flats", "Fractured Wasteland"]
const TIMES := [0.25, 0.48, 0.75]
const LIGHT := ["Noon", "Sunset", "Night"]
# Four campaigns cover all twenty directed edges in the current itinerary.
const REVIEW_SEEDS := [1080, 1100, 1041, 1163]

var routes: Dictionary[Vector2i, Vector2i] = {}
var _game: Node
var _preview: Preview
var _clock: DayNightCycle
var _selected: Vector2i
var _light := 0
var _busy := false
var _status: Label
var _title: Label
var _distance: Label
var _buttons: Dictionary[Vector2i, Button] = {}
@onready var _cover: ColorRect = $Review/Backdrop
@onready var _strip: PanelContainer = $Review/Strip


# A preview must neither roll nor persist the player's next campaign seed.
class ReviewTerrain extends "res://scripts/terrain/campaign_terrain.gd":
	func _apply_session_seed() -> void:
		pass


func _ready() -> void:
	_index_routes()
	_build_picker()
	_strip.add_theme_stylebox_override("panel", Hud.plate(Hud.GOLD, 20, 10))
	var stack := Style.stack(_strip, 3)
	_title = Style.label(stack, "", 32, Hud.GOLD)
	_distance = Style.label(stack, "", 26, Hud.WHITE)
	Style.label(stack, "W  Ride     R  Replay     T  Light     H  Hide     M  Crossings", 22, Hud.ICE)
	_show_picker()


func _index_routes() -> void:
	# Recompute indices when the designer edits the itinerary. Never assume
	# that a particular shortcut or tower still belongs to a given biome.
	for value in REVIEW_SEEDS + range(128):
		var plan := Campaign.build(value)
		if not plan:
			break
		var index := 0
		for visit in plan.stretches:
			if visit.following == -1 or visit.following == visit.biome:
				continue
			var pair := Vector2i(visit.biome, visit.following)
			if not routes.has(pair):
				routes[pair] = Vector2i(value, index)
			index += 1
		if routes.size() == NAMES.size() * (NAMES.size() - 1) or not Campaign.randomize_layout:
			break


func _build_picker() -> void:
	var panel := Style.panel($Review/Backdrop/Center, Vector2.ZERO)
	var stack := Style.stack(panel, 22)
	Style.label(stack, "BIOME CROSSINGS", 52, Hud.WHITE)
	Style.label(stack, "Choose a destination from any starting biome.   Each ride starts 300 m before the crossing.", 28, Hud.ICE)
	var grid := GridContainer.new()
	grid.columns = NAMES.size()
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 16)
	stack.add_child(grid)
	var number := 0
	for source in NAMES.size():
		Style.label(grid, "From " + NAMES[source], 28, Hud.GOLD).custom_minimum_size.x = 315
		for destination in NAMES.size():
			if source == destination:
				continue
			number += 1
			var pair := Vector2i(source, destination)
			var button := Style.button(grid, "%02d   %s" % [number, NAMES[destination]], _ride.bind(pair))
			button.custom_minimum_size = Vector2(290, 76)
			button.disabled = not routes.has(pair)
			_buttons[pair] = button
	_status = Style.label(stack, "", 26, Hud.WHITE)


func _show_picker() -> void:
	get_tree().paused = true
	if _game:
		_preview.rig.release_look_mouse()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_strip.hide()
	_cover.show()
	_status.text = "%d crossings available     /     Combat off     /     T  Change light in flight" % routes.size()
	if not routes.is_empty():
		var key: Vector2i = _selected if routes.has(_selected) else routes.keys()[0]
		_buttons[key].grab_focus()


func _ride(pair: Vector2i) -> void:
	if _busy or not routes.has(pair):
		return
	_busy = true
	_selected = pair
	_title.text = "%s   →   %s" % [NAMES[pair.x], NAMES[pair.y]]
	_status.text = "Loading    " + _title.text
	_cover.show()
	_strip.hide()
	var route := routes[pair]
	await get_tree().process_frame
	if not _game or _preview.ground.world_seed != route.x or _preview.rig.get_glider().is_run_ended():
		if not await _load_world(route.x):
			_busy = false
			_show_picker()
			_status.text = "Loading timed out. Choose a crossing to retry."
			return
	get_tree().paused = false
	if not _preview.can_skip():
		_busy = false
		_show_picker()
		return
	await _preview.skip_to(route.y, 300.0)
	_set_light()
	_preview.rig.capture_look_mouse()
	_cover.hide()
	_strip.show()
	_busy = false


func _load_world(value: int) -> bool:
	if _game:
		_game.queue_free()
		await get_tree().process_frame
	_game = Main.instantiate()
	var world := _game.get_node("SubViewport/GameWorld")
	var sample := world.get_node("TerrainManager") as Preview.Terrain
	# Retain the original node, its ready order and its scene overrides.
	var overrides := {}
	for property in ["biomes", "home_hangar", "relay_horizon", "sand_material", "track_node_path"]:
		overrides[property] = sample.get(property)
	sample.set_script(ReviewTerrain)
	for property in overrides:
		sample.set(property, overrides[property])
	sample.world_seed = value
	world.get_node("WeaponSelectMenu").open_on_ready = false
	_preview = world.get_node("CampaignPreview")
	_clock = world.get_node("DayNightCycle")
	get_tree().paused = false
	add_child(_game)
	get_tree().paused = true
	_preview.set_process_input(false)
	_preview.director.preview_run = true
	_preview.rig.get_node("GliderHUD").hide()
	_preview.rig.get_node("PlayerHealth").invulnerable = true
	world.get_node("VestigeCorner").hide()
	world.get_node("PauseMenu").set_process_input(false)
	for system in ["EnemyStreamSpawner", "BonusTowerGarrison", "BossDirector", "TowerVisitController", "NightSurvival"]:
		world.get_node(system).process_mode = PROCESS_MODE_DISABLED
	var deadline := Time.get_ticks_msec() + 45000
	while not _preview.director.startup_complete or sample.spawn_progress() < 1.0:
		if Time.get_ticks_msec() >= deadline:
			return false
		await get_tree().process_frame
	return true


func _set_light() -> void:
	_clock.time_normalized = TIMES[_light]
	_clock._apply_time_visuals()


func _process(_delta: float) -> void:
	if _cover.visible or _busy:
		return
	# Keep the wind and weather animated at a fixed sun angle for comparison.
	_clock.time_normalized = TIMES[_light]
	var offset := _preview.rig.get_glider().global_position.x + _preview.ground.transitions[routes[_selected].y]
	_distance.text = "%s    /    %d m %s crossing    /    Seed %d" % [
		LIGHT[_light], roundi(absf(offset)), "before" if offset > 0 else "past", _preview.ground.world_seed]


func _input(event: InputEvent) -> void:
	if _busy or _cover.visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_M, KEY_ESCAPE:
			_show_picker()
		KEY_R:
			_ride(_selected)
		KEY_T:
			_light = (_light + 1) % LIGHT.size()
			_set_light()
		KEY_H:
			_strip.visible = not _strip.visible
		_:
			return
	get_viewport().set_input_as_handled()
