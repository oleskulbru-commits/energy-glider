extends ColorRect

## F6 route browser. Load just the selected combat scene, keeping each visit's
## physics, rendering, loadout and enemy systems on their original viewport.
const World := preload("res://scripts/game/world_generator.gd")
const Spec := World.Spec
const Run := preload("res://scripts/test/biome_combat_run.gd")
const Style := preload("res://scripts/ui/menu_style.gd")
const Hud := preload("res://scripts/ui/flight_hud_style.gd")
const SCENES := {
	Spec.Biome.DUNES: "res://scenes/test/dunes_combat_test.tscn",
	Spec.Biome.BADLANDS: "res://scenes/test/badlands_combat_test.tscn",
	Spec.Biome.CANYONS: "res://scenes/test/procedural_canyons_test.tscn",
	Spec.Biome.SALT_FLATS: "res://scenes/test/salt_flats_combat_test.tscn",
	Spec.Biome.FRACTURED_WASTELAND: "res://scenes/test/fractured_combat_test.tscn",
}
const COLORS := [Color("e8bc77"), Color("e59773"), Color("f27350"), Color("9adadf"), Color("b6ace4")]
const MUTED := Color("adc0d0")

@export var world_seed := 7241
## Leave empty for a seeded itinerary. An authored route must total 40 towers.
@export var itinerary: Array[Spec] = []
var plan: World.Plan
var focus_tower := 1
var _launching := false
@onready var _visits: VBoxContainer = $Map/Scroll/Visits


func _ready() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Hud.lettering($Map/Header/Title, 54, Hud.WHITE)
	Hud.lettering($Map/Header/Seed, 29, Style.GOLD)
	Hud.lettering($Map/Summary, 26, MUTED)
	Hud.lettering($Map/Legend/Help, 24, MUTED)
	Hud.lettering($Map/Legend/Boss, 24, Hud.RED)
	Style.style($Map/Header/Reroll, true)
	$Map/Header/Reroll.pressed.connect(_reroll.bind(1))
	_refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.pressed and not event.is_echo() and event.keycode == KEY_N:
		get_viewport().set_input_as_handled()
		_reroll(-1 if event.shift_pressed else 1)


func _reroll(step: int) -> void:
	if not _launching:
		world_seed += step
		_refresh()


func _refresh() -> void:
	for child in _visits.get_children():
		_visits.remove_child(child)
		child.queue_free()
	plan = World.generate(world_seed, itinerary)
	$Map/Header/Seed.text = "SEED   %d" % world_seed
	if not plan:
		$Map/Summary.text = "Check the itinerary. Use valid biomes and assign exactly %d towers." % World.Schedule.SEGMENT_COUNT
		return
	var mode := "Procedural" if itinerary.is_empty() else "Custom"
	$Map/Summary.text = "%s   /   %d stretches   /   %d towers   /   %.1f km west" % [
			mode, plan.stretches.size(), plan.tower_distances.size(), plan.tower_distances[-1] / 1000.0]
	for visit in plan.stretches:
		_add_visit(visit)


func _add_visit(visit: World.Route.Stretch) -> void:
	var tint: Color = COLORS[visit.biome]
	var panel := PanelContainer.new()
	var box := Hud.plate(tint, 24, 8)
	box.bg_color = Color("142437").lerp(tint, 0.045)
	box.set_border_width_all(0)
	box.border_width_left = 6
	box.border_color = tint
	panel.add_theme_stylebox_override("panel", box)
	_visits.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	panel.add_child(row)
	var title := Label.new()
	title.text = Spec.Biome.keys()[visit.biome].replace("_", " ")
	Hud.lettering(title, 28, tint)
	title.custom_minimum_size.x = 330
	row.add_child(title)
	var length := Label.new()
	length.text = "%.1f km" % (visit.length_m / 1000.0)
	length.custom_minimum_size.x = 136
	Hud.lettering(length, 25, MUTED)
	row.add_child(length)
	var grid := GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 12)
	row.add_child(grid)
	for leg in visit.legs:
		var button := Button.new()
		button.text = "%02d" % leg.tower
		button.custom_minimum_size = Vector2(110, 56)
		button.tooltip_text = "Tower %02d   /   %.1f km from home" % [leg.tower, (visit.origin_m + leg.end_m) / 1000.0]
		Style.style(button)
		if leg.boss:
			button.add_theme_stylebox_override("normal", Style.box(Color("472e34"), Hud.RED, 8))
			button.add_theme_color_override("font_color", Hud.RED)
		grid.add_child(button)
		button.pressed.connect(_launch.bind(leg.tower))
		button.focus_entered.connect(func(): focus_tower = leg.tower)
		if leg.tower == focus_tower:
			button.grab_focus()


func _launch(tower: int) -> void:
	if _launching or plan == null:
		return
	var visit := plan.for_tower(tower)
	if not visit:
		return
	_launching = true
	$Map/Summary.text = "Loading tower %02d ..." % tower
	await get_tree().process_frame
	var session := Journey.new(plan, load(scene_file_path), itinerary)
	get_tree().change_scene_to_node.call_deferred(session.prepare(tower))


## Each stretch runs as the current scene so world-space effects, HUD, enemy
## targeting and the player all use the same viewport. The end tower acts as
## a loading boundary. Returning to the browser deliberately ends the attempt.
class Journey extends Node:
	var plan: World.Plan
	var browser: PackedScene
	var itinerary: Array[Spec]
	var trial: Run
	var terrain: Run.Ground

	func _init(world: World.Plan, menu: PackedScene, recipe: Array[Spec]) -> void:
		plan = world
		browser = menu
		itinerary = recipe

	func prepare(tower: int) -> Node:
		var visit := plan.for_tower(tower)
		var scene := (load(SCENES[visit.biome]) as PackedScene).instantiate()
		var course := scene.get_node("SubViewport/Course")
		terrain = course.get_node("TerrainManager")
		trial = course.get_node("EonDirector")
		terrain.world_seed = plan.world_seed
		terrain.world_stretch = visit
		trial.start_tower = tower - visit.legs[0].tower + 1
		var hint: Label = course.get_node("TestUI/Controls/Hint")
		hint.text = "%s   /   %02d–%02d      M  Route      R  Retry      L  Weapons      H  Hide" % [
				Spec.Biome.keys()[visit.biome].replace("_", " ").capitalize(), visit.legs[0].tower, visit.legs[-1].tower]
		var menu := course.get_node("UpgradeTowerMenu") as UpgradeTowerMenu
		menu.visit_finished.connect(_depart)
		scene.add_child(self)
		return scene

	func _input(event: InputEvent) -> void:
		if not event is InputEventKey or event.keycode != KEY_M or not event.pressed or event.is_echo():
			return
		if trial._loading or (get_tree().paused and not trial.loadout.is_open()):
			return
		get_viewport().set_input_as_handled()
		await _finish_streaming()
		var next := browser.instantiate()
		next.world_seed = plan.world_seed
		next.itinerary = itinerary
		next.focus_tower = trial.first_tower_index + trial._checkpoint() - 1
		get_tree().change_scene_to_node.call_deferred(next)

	func _depart(tower: int, bonus: bool, _picked: StringName) -> void:
		if bonus or trial._loading or tower != terrain.world_stretch.legs[-1].tower or not plan.for_tower(tower + 1):
			return
		await _finish_streaming()
		var journey := Journey.new(plan, browser, itinerary)
		var scene := journey.prepare(tower + 1)
		# Move the live inventory. Rebuilding it from weapon IDs loses
		# bundles, rerolls, God Mode adjustments and Keep Going rewards.
		var inventory := trial.upgrades
		var empty := journey.trial.get_node("../RunUpgradeState")
		inventory.get_parent().remove_child(inventory)
		empty.replace_by(inventory)
		empty.free()
		var health := trial.get_node("../PlayerRig/PlayerHealth") as PlayerHealth
		journey.trial.run_started.connect(journey._resume.bind(health.current, trial._day_night.time_normalized), CONNECT_ONE_SHOT)
		get_tree().change_scene_to_node.call_deferred(scene)

	func _resume(hp: int, time: float) -> void:
		# The moved inventory has already run _ready in the previous scene.
		trial.upgrades._connect_director()
		trial.upgrades.weapons_changed.emit()
		trial.upgrades.upgrades_changed.emit()
		var health := trial.get_node("../PlayerRig/PlayerHealth") as PlayerHealth
		health.current = mini(hp, health.get_max())
		health.health_changed.emit(health.current, health.get_max())
		trial._day_night.time_normalized = time
		trial._day_night._apply_time_visuals()

	func _finish_streaming() -> void:
		trial._loading = true
		trial.loading.show()
		get_tree().paused = true
		trial.enemies.clear_stream()
		await get_tree().process_frame
		while not terrain.course_ready():
			await get_tree().process_frame
