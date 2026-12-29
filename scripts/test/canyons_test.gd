extends "res://scripts/test/badlands_test.gd"

## Standalone F6 course. Start at the first fork for a quick look.
## R runs the entire dune-to-dune crossing from the usual starting ridge.
const CanyonTerrain := preload("res://scripts/test/canyons_terrain.gd")
const Encounters := preload("res://scripts/test/canyons_combat.gd")
const Plan := CanyonTerrain.Plan
const SEEDS := Plan.TEST_SEEDS
@export var enemies_enabled := true
var _seed_step := 0
var _shadow_distance: float
var _checkpoint: Vector3
var _checkpoint_yaw: float
@onready var _manager := terrain as CanyonTerrain
@onready var _clear_aerial := environment.fog_aerial_perspective
@onready var combat: Encounters = $Encounters
@onready var _overview := Camera3D.new()
@onready var _guides := Control.new()


func _ready() -> void:
	super._ready()
	var camera := rig.get_follow_camera()
	camera.default_pitch_deg = 12.0
	camera.reset_follow_state()
	_shadow_distance = $Sun.directional_shadow_max_distance
	add_child(_overview)
	_overview.projection = Camera3D.PROJECTION_ORTHOGONAL
	_overview.keep_aspect = Camera3D.KEEP_WIDTH
	_overview.size = CanyonTerrain.MAP_WIDTH
	_overview.far = 3100.0
	_overview.position = Vector3(Heights.MIDDLE_X, 1600.0, 0.0)
	_overview.look_at(Vector3(Heights.MIDDLE_X, 0.0, 0.0), Vector3.BACK)
	_overview.environment = environment.duplicate()
	_overview.environment.fog_enabled = false
	$HUD.add_child(_guides)
	$HUD.move_child(_guides, 0)
	_guides.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guides.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_guides.draw.connect(_draw_map)
	_set_overview(_manager.surveying)
	# PlayerRig captures the original spawn in its deferred setup.
	_show_fork.call_deferred()


func _show_fork() -> void:
	var reach := _manager.plan.reaches[0]
	var approach := reach.lines(reach.preview)
	var z := (approach.x + approach.y) * 0.5
	var ahead := reach.lines(reach.nose)
	var yaw := atan2(reach.preview - reach.nose, (ahead.x + ahead.y) * 0.5 - z)
	_jump_facing(Vector3(-reach.preview, 0.0, z), yaw)


func _set_overview(enabled: bool) -> void:
	_manager.surveying = enabled
	loading.show()
	glider.freeze = true
	combat.set_active(false)
	rig.visible = not enabled
	_guides.visible = enabled and info.visible
	$Sun.directional_shadow_max_distance = 3500.0 if enabled else _shadow_distance
	if enabled:
		_overview.make_current()
		title.text = "CANYONS    /    Seed %d    /    West →" % terrain.world_seed
		$HUD/Info/Rows/Hint.text = "White  Wide channel    Blue  Inside cut    M  Fly    H  Hide    P/N  Seeds"
	else:
		rig.get_follow_camera().make_current()
		_update_flight_hint()


func _update_flight_hint() -> void:
	$HUD/Info/Rows/Hint.text = (
		"Seed %d    P/N  Seeds    M  Map    C  View    H  Hide    R  Full run\n" % terrain.world_seed
		+ "1–3  Towers    4/5  First fork    6/7  Second fork    Space  Jump\n"
		+ "F  Enemies %s    T  Retry    V  Cliffs %s" % [
			"ON    Burst rifle" if enemies_enabled else "OFF", "ON" if _manager.cliff_detail else "OFF"]
	)
	$PlayerRig/Glider/PlayerHealthBar.visible = enemies_enabled and info.visible


func _jump_facing(point: Vector3, yaw: float) -> void:
	_checkpoint = point
	_checkpoint_yaw = yaw
	combat.set_active(false)
	super._jump_facing(point, yaw)
	combat.reset()


func _draw_map() -> void:
	var ink := Color("091426")
	var scale_px := maxf(0.7, _guides.size.x / 1600.0)
	var line := PackedVector2Array()
	var cut := PackedVector2Array()
	for west in range(250, 2251, 5):
		var outer := _overview.unproject_position(Vector3(-west, 0, _manager.plan.route_z(west)))
		var inner := _overview.unproject_position(Vector3(-west, 0, _manager.plan.route_z(west, true)))
		line.append(outer)
		if inner.distance_to(outer) > 8.0 * scale_px and (cut.is_empty() or cut[-1].distance_to(inner) > 12.0 * scale_px):
			cut.append(inner)
	_guides.draw_polyline(line, ink, 7.0 * scale_px, true)
	_guides.draw_polyline(line, HUD.WHITE, 3.5 * scale_px, true)
	for point in cut:
		_guides.draw_circle(point, 5.0 * scale_px, ink, true, -1.0, true)
		_guides.draw_circle(point, 3.5 * scale_px, HUD.ICE, true, -1.0, true)
	for tower in towers:
		var pin := _overview.unproject_position(tower.global_position)
		_guides.draw_circle(pin, 17 * scale_px, ink, true, -1.0, true)
		_guides.draw_circle(pin, 14 * scale_px, HUD.GOLD, true, -1.0, true)
		HUD.instrument(_guides, pin + Vector2(-5, 7) * scale_px, str(tower.tower_index), roundi(20 * scale_px), ink)
	var edge := Vector2.ONE * 10 * scale_px
	var p := _overview.unproject_position(glider.global_position).clamp(edge, _guides.size - edge)
	_guides.draw_circle(p, 9 * scale_px, ink, true, -1.0, true)
	_guides.draw_circle(p, 6 * scale_px, HUD.RED, true, -1.0, true)


func _approach(west: float, inside := false) -> void:
	var z := _manager.plan.route_z(west, inside)
	var yaw := atan2(-36.0, _manager.plan.route_z(west + 36.0, inside) - z)
	_jump_facing(Vector3(-west, 0.0, z), yaw)


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.is_echo():
		return
	match event.keycode:
		KEY_N, KEY_P:
			_seed_step = 1 if event.keycode == KEY_N else -1
		KEY_M:
			_set_overview(not _manager.surveying)
		KEY_H:
			info.visible = not info.visible
			_guides.visible = _manager.surveying and info.visible
			$PlayerRig/Glider/PlayerHealthBar.visible = enemies_enabled and info.visible
		KEY_V:
			_manager.toggle_cliff_detail()
			if not _manager.surveying:
				_update_flight_hint()
		KEY_F:
			if _manager.surveying:
				return
			enemies_enabled = not enemies_enabled
			if not glider.is_run_ended():
				combat.reset()
			combat.set_active(enemies_enabled and not loading.visible)
			_update_flight_hint()
		KEY_R, KEY_T, KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7:
			if _manager.surveying:
				_set_overview(false)
			if event.keycode == KEY_R:
				_jump_to(rig.get_spawn_position())
			elif event.keycode == KEY_T:
				_jump_facing(_checkpoint, _checkpoint_yaw)
			elif event.keycode <= KEY_3:
				_approach(-towers[event.keycode - KEY_1].position.x - 220.0)
			else:
				var reach := _manager.plan.reaches[int(event.keycode >= KEY_6)]
				_approach(reach.fork - 115.0, event.keycode == KEY_5 or event.keycode == KEY_7)
		_:
			return
	get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if _seed_step and terrain.course_ready():
		_change_seed(_seed_step)
		return
	if loading.visible:
		if not terrain.course_ready():
			return
		for tower in towers:
			tower.snap_to_terrain()
		rig.snap_camera_now()
		glider.freeze = _manager.surveying
		loading.hide()
		combat.set_active(enemies_enabled and not _manager.surveying)
		_guides.queue_redraw()
	if _manager.surveying:
		return
	if glider.is_run_ended():
		title.text = "DOWN    /    T  Retry checkpoint    R  Full run"
		return
	var p := glider.global_position
	# Quantize the weight itself so a small final step still reaches clear sky.
	var blend := snappedf(terrain.region_at(p), 0.001)
	if _last_blend != blend:
		_last_blend = blend
		environment.fog_light_color = clear_haze.lerp(CanyonTerrain.HAZE_COLOR, blend)
		environment.fog_density = lerpf(0.00085, CanyonTerrain.HAZE_DENSITY, blend)
		environment.fog_aerial_perspective = lerpf(_clear_aerial, CanyonTerrain.AERIAL_PERSPECTIVE, blend)
		$DayNightCycle.set_horizon_haze(Color(environment.fog_light_color, CanyonTerrain.HORIZON_OPACITY * blend))
	var region := "CANYONS" if blend > 0.93 else ("CANYON MOUTH" if blend > 0.07 else "DUNES")
	var target := "Route complete"
	for tower in towers:
		var west := p.x - tower.position.x
		if west >= 0.0:
			target = "Tower %d    %d m" % [tower.tower_index, ceili(west)]
			break
	title.text = "%s    /    %s    /    %d m/s" % [region, target, roundi(glider.get_horizontal_speed())]


func _change_seed(step: int) -> void:
	var index := SEEDS.find(terrain.world_seed)
	if index < 0 and step < 0:
		index = 0
	var tree := get_tree()
	var packed := load(tree.current_scene.scene_file_path) as PackedScene
	var next := packed.instantiate()
	next.get_node("SubViewport/Course").enemies_enabled = enemies_enabled
	var manager: CanyonTerrain = next.get_node("SubViewport/Course/TerrainManager")
	manager.world_seed = SEEDS[posmod(index + step, SEEDS.size())]
	manager.surveying = _manager.surveying
	manager.cliff_detail = _manager.cliff_detail
	tree.change_scene_to_node(next)
