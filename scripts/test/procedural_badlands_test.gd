extends "res://scripts/test/badlands_test.gd"

## F6 sandbox. The inspector seed is also usable outside the five presets.
const GeneratedTerrain := preload("res://scripts/test/procedural_badlands_terrain.gd")
const SEEDS := GeneratedTerrain.Plan.TEST_SEEDS
const ROUTES := [KEY_4, KEY_5, KEY_7, KEY_8, KEY_9, KEY_0, KEY_MINUS, KEY_EQUAL]

var _seed_step := 0
var _shadow_distance: float
var _flight_hint: String
@onready var _overview := Camera3D.new()
@onready var _manager := terrain as GeneratedTerrain


func _ready() -> void:
	super._ready()
	_shadow_distance = $Sun.directional_shadow_max_distance
	add_child(_overview)
	_overview.projection = Camera3D.PROJECTION_ORTHOGONAL
	_overview.keep_aspect = Camera3D.KEEP_WIDTH
	_overview.size = GeneratedTerrain.MAP_WIDTH
	_overview.far = 3100.0
	_overview.position = Vector3(Heights.MIDDLE_X, 1600.0, 0.0)
	_overview.look_at(Vector3(Heights.MIDDLE_X, 0.0, 0.0), Vector3.BACK)
	_overview.environment = environment.duplicate()
	_overview.environment.fog_enabled = false
	var count := _manager.layout().mesas.size()
	var shortcuts := "7890-=".left(maxi(count - 2, 0))
	_flight_hint = (
		"Seed %d    P/N  Seeds    M  Map    R  Restart    H  Hide\n" % terrain.world_seed
		+ "1–3  Towers    4/5  Jumps    6  Arch    %s  Shelves    Space  Jump" % shortcuts
	)
	_set_overview(_manager.surveying)


func _set_overview(enabled: bool) -> void:
	_manager.surveying = enabled
	loading.show()
	glider.freeze = true
	rig.visible = not enabled
	$Sun.directional_shadow_max_distance = 3500.0 if enabled else _shadow_distance
	if enabled:
		_overview.make_current()
		title.text = "BADLANDS    /    Seed %d    /    West →" % terrain.world_seed
		$HUD/Info/Rows/Hint.text = "P/N  Seeds    M  Return to flight    H  Hide"
	else:
		rig.get_follow_camera().make_current()
		$HUD/Info/Rows/Hint.text = _flight_hint


func _process(delta: float) -> void:
	# Let the viewport finish dispatching the key and the last worker
	# finish its chunk before replacing the scene.
	if _seed_step and terrain.course_ready():
		_change_seed(_seed_step)
		return
	if not _manager.surveying:
		super._process(delta)
	elif loading.visible and terrain.course_ready():
		for tower in towers:
			tower.snap_to_terrain()
		loading.hide()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.is_echo():
		return
	var plan := _manager.layout()
	var route := ROUTES.find(event.keycode)
	if event.keycode == KEY_N or event.keycode == KEY_P:
		_seed_step = 1 if event.keycode == KEY_N else -1
	elif event.keycode == KEY_M:
		_set_overview(not _manager.surveying)
	elif _manager.surveying and event.keycode != KEY_H:
		return
	elif event.keycode == KEY_2 or event.keycode == KEY_3:
		var west := -towers[event.keycode - KEY_1].position.x - 220.0
		var z := plan.wash_z(west)
		var yaw := atan2(-36.0, plan.wash_z(west + 36.0) - z)
		_jump_facing(Vector3(-west, 0.0, z), yaw)
	elif event.keycode == KEY_6:
		_jump_to(Vector3(plan.arch.x + 152.0, 0.0, plan.arch.y))
	elif route >= 0:
		if route < plan.mesas.size():
			var mesa := plan.mesas[route]
			var yaw := atan2(mesa.direction.x, mesa.direction.y)
			_jump_facing(Vector3(mesa.start.x, 0.0, mesa.start.y), yaw)
	else:
		super._unhandled_key_input(event)
		return
	get_viewport().set_input_as_handled()


func _change_seed(step: int) -> void:
	var index := SEEDS.find(terrain.world_seed)
	if index < 0 and step < 0:
		index = 0
	var tree := get_tree()
	var packed := load(tree.current_scene.scene_file_path) as PackedScene
	var next := packed.instantiate()
	var manager: GeneratedTerrain = next.get_node("SubViewport/Course/TerrainManager")
	manager.world_seed = SEEDS[posmod(index + step, SEEDS.size())]
	manager.surveying = _manager.surveying
	tree.change_scene_to_node(next)
