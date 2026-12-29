extends "res://scripts/test/fractured_wasteland_test.gd"

## F6 only. Use a preset or enter any world_seed on TerrainManager.
const Generated := preload("res://scripts/test/procedural_fractured_terrain.gd")
const Combat := preload("res://scripts/test/fractured_combat.gd")
const Descent := preload("res://scripts/test/fractured_fall.gd")
const SEEDS := Generated.Plan.TEST_SEEDS
const RAMP_KEYS := [KEY_7, KEY_8, KEY_9, KEY_0]
var _seed_step := 0
var _shadow_distance: float
var _pending_checkpoint := false
var _descent := Descent.new()
@onready var _overview := Camera3D.new()
@onready var _manager := terrain as Generated
@onready var _routes := Control.new()
@onready var _combat: Combat = $Combat
@onready var _status: PanelContainer = $HUD/CombatStatus
@onready var _flight_hud: CanvasLayer = $PlayerRig/GliderHUD


func _enter_tree() -> void:
	Combat.install_player_systems($PlayerRig)


func _ready() -> void:
	super._ready()
	add_child(_descent)
	_descent.setup(glider as WastelandGlider)
	_status.add_theme_stylebox_override("panel", HUD.plate(HUD.ICE))
	HUD.lettering($HUD/CombatStatus/Rows/Title, 22, HUD.ICE)
	HUD.lettering($HUD/CombatStatus/Rows/Loadout, 17, HUD.WHITE)
	HUD.lettering($HUD/CombatStatus/Rows/Hint, 17, HUD.WHITE)
	# See over the near lip with enough room to judge the far landing.
	var camera := rig.get_follow_camera()
	camera.distance_presets = [3.8, 6.0, 10.0, 18.0, 32.0]
	camera.default_pitch_deg = 27.0
	camera.cycle_distance_preset()
	camera.reset_follow_state()
	_shadow_distance = $Sun.directional_shadow_max_distance
	add_child(_overview)
	_overview.projection = Camera3D.PROJECTION_ORTHOGONAL
	_overview.keep_aspect = Camera3D.KEEP_WIDTH
	_overview.size = Generated.MAP_WIDTH
	_overview.far = 3100.0
	_overview.position = Vector3(Heights.MIDDLE_X, 1600.0, 0.0)
	_overview.look_at(Vector3(Heights.MIDDLE_X, 0.0, 0.0), Vector3.BACK)
	_overview.environment = environment.duplicate()
	_overview.environment.fog_enabled = false
	$HUD.add_child(_routes)
	$HUD.move_child(_routes, 0)
	_routes.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_routes.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_routes.draw.connect(_draw_routes)
	_set_overview(_manager.surveying)


func _set_overview(enabled: bool) -> void:
	_manager.surveying = enabled
	loading.show()
	glider.freeze = true
	if enabled:
		_combat.pause_for_map(true)
	rig.visible = not enabled
	_routes.visible = enabled and info.visible
	$Sun.directional_shadow_max_distance = 3500.0 if enabled else _shadow_distance
	if enabled:
		_overview.make_current()
		_manager.set_haze(Color.BLACK, 0.0)
		title.text = "FRACTURED WASTELAND    /    Seed %d    /    West →" % terrain.world_seed
		$HUD/Info/Rows/Hint.text = (
			"Solid  %d gaps    Dotted  %d gaps    Gold arrows  Ramps\n" % [
				_manager.plan.jump_count(false), _manager.plan.jump_count(true)]
			+ "7/8/9/0  Try ramp    P/N  Seeds    M  Flight    H  Hide guides"
		)
	else:
		_last_blend = -1.0
		rig.get_follow_camera().make_current()
		$HUD/Info/Rows/Hint.text = (
			"Seed %d    P/N  Seeds    M  Map    C  View    H  Hide    R  Restart\n" % terrain.world_seed
			+ "1–3 Towers   4 Shelves   5 Long jumps   6 Mid   7/8/9/0 Ramps   Space Jump"
		)


func _draw_routes() -> void:
	# Project the actual seed into the overhead camera. The glider never
	# follows these guides automatically, even at a route checkpoint.
	var ink := Color("091426")
	var scale_px := maxf(0.7, _routes.size.x / 1600.0)
	var line := PackedVector2Array()
	var last := Vector2.INF
	for west in range(300, 2201, 4):
		var shelf := Vector3(-west, 0, _manager.plan.route_z(west))
		var leap := Vector3(-west, 0, _manager.plan.route_z(west, true))
		line.append(_overview.unproject_position(shelf))
		var dot := _overview.unproject_position(leap)
		if dot.distance_to(line[-1]) > 9 * scale_px and dot.distance_to(last) > 14 * scale_px:
			_routes.draw_circle(dot, 6 * scale_px, ink, true, -1.0, true)
			_routes.draw_circle(dot, 4 * scale_px, HUD.ICE, true, -1.0, true)
			last = dot
	_routes.draw_polyline(line, ink, 8 * scale_px, true)
	_routes.draw_polyline(line, HUD.WHITE, 4 * scale_px, true)
	for i in _manager.plan.ramps.size():
		var ramp := _manager.plan.ramps[i]
		var lip := _overview.unproject_position(Vector3(ramp.lip.x, 0, ramp.lip.y))
		var start := _overview.unproject_position(Vector3(ramp.start.x, 0, ramp.start.y))
		var forward := start.direction_to(lip) * scale_px
		var side := forward.orthogonal() * 10.0
		var chevron := PackedVector2Array([lip - forward * 12 + side, lip, lip - forward * 12 - side])
		_routes.draw_polyline(chevron, ink, 10 * scale_px, true)
		_routes.draw_polyline(chevron, HUD.GOLD, 5 * scale_px, true)
		var label := lip - forward * 28
		_routes.draw_circle(label, 12 * scale_px, ink, true, -1.0, true)
		HUD.instrument(_routes, label + Vector2(-5, 6) * scale_px, str((i + 7) % 10), roundi(17 * scale_px), HUD.GOLD)
	for tower in towers:
		var pin := _overview.unproject_position(tower.global_position)
		_routes.draw_circle(pin, 19 * scale_px, ink, true, -1.0, true)
		_routes.draw_circle(pin, 16 * scale_px, HUD.GOLD, true, -1.0, true)
		HUD.instrument(_routes, pin + Vector2(-6, 8) * scale_px, str(tower.tower_index), roundi(22 * scale_px), ink)
	var edge := Vector2.ONE * 23 * scale_px
	var p := _overview.unproject_position(glider.global_position).clamp(edge, _routes.size - edge)
	var ahead := -Vector2(sin(glider.get_yaw()), cos(glider.get_yaw())) * scale_px
	var wing := ahead.orthogonal() * 11.0
	var arrow := PackedVector2Array([p + ahead * 19, p - ahead * 12 + wing, p - ahead * 6, p - ahead * 12 - wing])
	_routes.draw_colored_polygon(arrow, HUD.WHITE)
	arrow.append(arrow[0])
	_routes.draw_polyline(arrow, ink, 3 * scale_px, true)


func _physics_process(delta: float) -> void:
	if _manager.surveying or loading.visible:
		return
	var board := glider as WastelandGlider
	if board.fall_depth > 0.0:
		info.modulate.a = 1.0 - smoothstep(0.25, 2.0, board.fall_depth)
		_descent.track(board, rig.get_follow_camera(), delta)
		if board.is_run_ended() and not _fall.visible:
			_fall.modulate.a = 0.0
			_fall.show()
	else:
		_descent.reset()
		super._physics_process(delta)
		if glider.is_run_ended() and not _fall.visible:
			$HUD/Fall/Message/Title.text = "GLIDER DESTROYED"
			_fall.modulate.a = 0.0
			_fall.show()


func _jump_facing(point: Vector3, yaw: float) -> void:
	# Move the streaming window first. A raycast before the target chunk
	# has collision would put the glider on the floor of the abyss.
	_combat.reset_encounter()
	_descent.reset()
	_fall.hide()
	$HUD/Fall/Message/Title.text = "LOST IN THE CREVASSE"
	loading.show()
	glider.freeze = true
	glider.teleport_to(point, yaw)
	terrain.ensure_loaded_at(point)
	_pending_checkpoint = true


func _process(delta: float) -> void:
	# Finish input dispatch and outstanding terrain jobs before switching.
	if _seed_step and terrain.course_ready():
		_change_seed(_seed_step)
		return
	if not _manager.surveying:
		if _pending_checkpoint and terrain.course_ready():
			_pending_checkpoint = false
			super._jump_facing(glider.global_position, glider.get_yaw())
		if _descent.active and _fall.visible:
			# Retry is live immediately. Reveal the message after the light dies.
			_fall.modulate.a = smoothstep(Descent.LOST, Descent.LOST + 0.63, _descent.elapsed)
		else:
			super._process(delta)
		if not loading.visible:
			_combat.pause_for_map(false)
	elif loading.visible and terrain.course_ready():
		for tower in towers:
			tower.snap_to_terrain()
		loading.hide()
	_update_combat_hud()


func _update_combat_hud() -> void:
	_status.visible = info.visible and not (_manager.surveying or loading.visible or _fall.visible)
	_flight_hud.visible = _status.visible and _combat.enabled and not _descent.active
	if not _status.visible:
		return
	_status.modulate.a = info.modulate.a
	$HUD/CombatStatus/Rows/Loadout.visible = _combat.enabled
	if _combat.enabled:
		$HUD/CombatStatus/Rows/Title.text = "COMBAT    /    %d %s" % [
			_combat.kills, "KILL" if _combat.kills == 1 else "KILLS"]
		$HUD/CombatStatus/Rows/Loadout.text = _combat.kit_label
		$HUD/CombatStatus/Rows/Hint.text = "V  Loadout %d/%d      B  Free flight" % [
			_combat.kit + 1, Combat.KITS.size()]
	else:
		$HUD/CombatStatus/Rows/Title.text = "FREE FLIGHT"
		$HUD/CombatStatus/Rows/Hint.text = "B  Combat on"


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.is_echo():
		return
	match event.keycode:
		KEY_P, KEY_N:
			_seed_step = 1 if event.keycode == KEY_N else -1
		KEY_M:
			if not _fall.visible and (glider as WastelandGlider).fall_depth <= 0.0:
				_set_overview(not _manager.surveying)
		KEY_H:
			info.visible = not info.visible
			_routes.visible = _manager.surveying and info.visible
		KEY_7, KEY_8, KEY_9, KEY_0:
			var ramp := _manager.plan.ramps[RAMP_KEYS.find(event.keycode)]
			var aim := ramp.target - ramp.start
			if _manager.surveying:
				_set_overview(false)
			_jump_facing(Vector3(ramp.start.x, 0.0, ramp.start.y), atan2(aim.x, aim.y))
		_:
			if _manager.surveying:
				return
			match event.keycode:
				KEY_B, KEY_V:
					if glider.is_run_ended() or loading.visible:
						return
					if event.keycode == KEY_B:
						_combat.toggle()
					elif _combat.enabled:
						_combat.cycle_kit()
				KEY_2:
					_jump_to(Vector3(-450.0, 0.0, 0.0))
				KEY_4, KEY_5:
					var fast: bool = event.keycode == KEY_5
					var west := Generated.Plan.ENTRY
					var ahead := 36.0
					var approach := _manager.plan.forks[0]
					# A shared approach would give both keys the same view
					# out in the dunes. Aim from the shared shelf into each fork.
					if approach.join == approach.extent:
						west = Generated.Plan.CENTER - approach.extent
						var landings := approach.leaps if fast else approach.shelves
						ahead = approach.extent - landings[-2]
					var z := _manager.plan.route_z(west, fast)
					var yaw := atan2(-ahead, _manager.plan.route_z(west + ahead, fast) - z)
					_jump_facing(Vector3(-west, 0.0, z), yaw)
				KEY_6:
					_jump_to(Vector3(Heights.MIDDLE_X, 0.0, 0.0))
				_:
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
	var manager: Generated = next.get_node("SubViewport/Course/TerrainManager")
	manager.world_seed = SEEDS[posmod(index + step, SEEDS.size())]
	manager.surveying = _manager.surveying
	var combat: Combat = next.get_node("SubViewport/Course/Combat")
	combat.enabled = _combat.enabled
	combat.kit = _combat.kit
	tree.change_scene_to_node(next)
