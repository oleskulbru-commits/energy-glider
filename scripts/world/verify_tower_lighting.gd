extends SceneTree

const Tower := preload("res://scenes/world/upgrade_tower.tscn")
const Hangar := preload("res://scenes/world/home_tower.tscn")
const Lighting := preload("res://scripts/world/tower_floodlights.gd")

var _failed := false


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _spawn(parent: Node, index: int) -> Lighting:
	var tower := Tower.instantiate() as UpgradeTower
	parent.add_child(tower)
	# Same initialization order as OutpostSpawner.
	tower.tower_index = index
	tower.is_home = index == 0
	return tower.get_node("Floodlights")


func _check_lit(rig: Lighting, count: int, label: String) -> void:
	_check(rig.get_node("Beacon").visible == (count > 0), label + ": wrong beacon state")
	_check_emission(rig, count > 0, label)
	for i in rig._lights.size():
		var lit := i < count
		var light := rig._lights[i]
		_check(light.is_visible_in_tree() == lit, label + ": wrong lamp state")
		_check(light.get_node("Dust").is_visible_in_tree() == lit, label + ": detached dust shaft")


func _check_emission(rig: Lighting, lit: bool, label: String) -> void:
	var visual := rig.get_node("../OutpostVisual")
	var warning: ShaderMaterial
	for path in [^"Structure", ^"Approach", ^"Horizon"]:
		var model := visual.get_node(path) as MeshInstance3D
		var lamps := 0
		for i in model.mesh.get_surface_count():
			var source := model.mesh.surface_get_material(i) as StandardMaterial3D
			if source == null or not Lighting.NIGHT_EMISSION.has(source.resource_name):
				continue
			lamps += 1
			var active := model.get_active_material(i)
			if source.resource_name == Lighting.OBSTRUCTION_LIGHTS and not rig._lights.is_empty():
				var lamp := active as ShaderMaterial
				_check(lamp != null and lamp.shader == Lighting.OBSTRUCTION_SHADER,
						"%s: missing warning flash on %s" % [label, path])
				if lamp == null:
					continue
				_check(warning == null or lamp == warning, label + ": LODs must share the warning light")
				warning = lamp
				var peak: float = Lighting.NIGHT_EMISSION[source.resource_name] if lit else source.emission_energy_multiplier
				_check(lamp.get_shader_parameter(&"peak_energy") == peak, label + ": wrong warning intensity")
			elif lit:
				_check(active is StandardMaterial3D and active.emission_energy_multiplier > source.emission_energy_multiplier,
						"%s: dim %s on %s" % [label, source.resource_name, path])
			else:
				_check(active == source, "%s: night material left on %s" % [label, path])
		_check(lamps == (3 if path == ^"Structure" else 2), "%s: missing lamps on %s" % [label, path])


func _check_transfer(model: MeshInstance3D, slot: int, shared: bool, channel := Mesh.ARRAY_CUSTOM0) -> void:
	var arrays := model.mesh.surface_get_arrays(slot)
	var label := "%s / %d" % [model.name, slot]
	if arrays[channel] == null or (shared and arrays[Mesh.ARRAY_CUSTOM1] == null):
		_check(false, "Missing bake on " + label)
		return
	var data: PackedByteArray = arrays[channel]
	var sky := false
	var ground := false
	for i in range(0, data.size(), 4):
		sky = sky or data[i] > 0
		ground = ground or data[i + 1] > 0
		if sky and ground:
			break
	_check(data.size() == arrays[Mesh.ARRAY_VERTEX].size() * 4 and sky and ground,
			"Missing diffuse transfer on " + label)
	if shared:
		var bonus: PackedByteArray = arrays[Mesh.ARRAY_CUSTOM1]
		_check(bonus.size() == data.size() and bonus != data, "Missing radar occlusion on " + label)


func _check_bake(tower: UpgradeTower) -> void:
	var visual := tower.get_node("OutpostVisual")
	var service := visual.get_node("ServiceWorks") as MeshInstance3D
	var paint := service.material_override as ShaderMaterial
	var sand := preload("res://assets/materials/sand.tres")
	_check(paint.get_shader_parameter(&"settled_sand") == sand.albedo_texture
			and paint.get_shader_parameter(&"deposit_tint") == SandMaterial.dune_tint(sand),
			"Service dust must match the dunes")
	_check(paint.get_shader_parameter(&"tower_bake") == true, "Service bays need indirect light")
	if tower.is_home:
		_check_transfer(service, 0, false, Mesh.ARRAY_CUSTOM1)
		_check_transfer(visual.get_node("Relay"), 0, false)
	else:
		_check_transfer(service, 0, true)
		for path in [^"Radar/Receiver", ^"Radar/Silhouette"]:
			var radar := visual.get_node(path) as MeshInstance3D
			_check_transfer(radar, 0, false)
			_check(radar.material_override == paint, "Radar needs the service light palette")
	for path in [^"Structure", ^"Approach", ^"Horizon"]:
		var hull := visual.get_node(path) as MeshInstance3D
		for slot in ([1] if path == ^"Horizon" else [1, 2]):
			_check_transfer(hull, slot, not tower.is_home)
			var src := hull.mesh.surface_get_material(slot) as StandardMaterial3D
			var mat := hull.get_active_material(slot) as ShaderMaterial
			_check(mat != null and mat.get_shader_parameter(&"albedo_tex") == src.albedo_texture
					and mat.get_shader_parameter(&"settled_sand") == sand.albedo_texture
					and mat.get_shader_parameter(&"orm") == src.roughness_texture
					and mat.get_shader_parameter(&"normal_tex") == src.normal_texture
					and mat.get_shader_parameter(&"uv_scale") == Vector2(src.uv1_scale.x, src.uv1_scale.y),
					"Baked finish changed the texture grid on " + str(path))
	if tower.is_home:
		return
	for bonus in [true, false]:
		tower.is_bonus = bonus
		for path in [^"Structure", ^"Approach", ^"Horizon"]:
			_check(visual.get_node(path).get_instance_shader_parameter(&"bonus_relay") == bonus,
					"Wrong indirect light after changing relay type")


func _run() -> void:
	var clock := DayNightCycle.new()
	clock.day_phase_sec = 8.0
	clock.night_phase_sec = 8.0
	clock.start_offset_sec = 4.0
	root.add_child(clock)
	clock.set_process(false)
	var rig := _spawn(root, 1)
	var home := _spawn(root, 0)
	var solis := Hangar.instantiate() as UpgradeTower
	root.add_child(solis)
	var hangar_lights := solis.get_node("Floodlights") as Lighting
	var title := SubViewport.new()
	root.add_child(title)
	var menu_clock := DayNightCycle.new()
	menu_clock.start_offset_sec = 120.0
	title.add_child(menu_clock)
	menu_clock.set_process(false)
	menu_clock.remove_from_group(&"day_night_cycle")
	var backdrop := _spawn(title, 1)
	await process_frame
	_check_bake(rig.get_parent())
	_check_bake(solis)
	var paint := rig.get_node("../OutpostVisual/ServiceWorks").material_override as ShaderMaterial
	var deck := solis.get_node("OutpostVisual/ServiceWorks").material_override as ShaderMaterial
	_check(solis.get_node("OutpostVisual/Relay").material_override == paint and deck != paint,
			"Share relay paint and keep the Solis deck finish separate")
	var menu_paint := backdrop.get_node("../OutpostVisual/ServiceWorks").material_override as ShaderMaterial
	var sand: Vector3 = paint.get_shader_parameter(&"tower_sand")
	var daylight: Vector3 = paint.get_shader_parameter(&"tower_daylight")
	var power: float = paint.get_shader_parameter(&"tower_power")
	_check(deck.get_shader_parameter(&"tower_daylight") == daylight, "Match the shell to daylight")
	_check(sand.x > sand.y and sand.y > sand.z and sand.z > 0.0, "No warm daylight bounce")
	_check(daylight.z > sand.z and daylight.y > sand.y, "Mineral light inherited the red sand tint")
	_check(menu_paint != paint, "Title and gameplay lighting must be independent")
	_check(rig._lights.size() == 4, "Each upgrade tower needs four floodlights")
	_check(hangar_lights._lights.size() == 4 and not solis.is_upgrade_stop(), "Solis lighting or role changed")
	_check_lit(hangar_lights, 0, "Hangar by day")
	for i in rig._lights.size():
		var light := rig._lights[i]
		var ray := -light.global_basis.z
		var origin := light.global_position
		var target := origin + ray * (-origin.y / ray.y)
		var edge := target.normalized() * AntennaState.HUB_RADIUS_M
		var previous := rig._lights[i - 1].global_position
		_check(origin.is_equal_approx(previous.rotated(Vector3.UP, PI / 2.0)), "Unevenly spaced lamps")
		_check(ray.y < 0.0 and target.length() > Lighting.OutpostVisual.LEG_RADIUS, "Light hits a leg")
		_check(
			origin.distance_to(edge) < light.spot_range and ray.angle_to(edge - origin) < deg_to_rad(light.spot_angle),
			"Light should reach the hub edge"
		)
		_check(light.distance_fade_enabled, "Distant towers must fade out the ground lights")
	_check_lit(rig, 0, "Day")
	clock._process(4.1)
	var sequence := rig._sequence
	if sequence == null:
		push_error("Dusk should start the switch-on sequence")
		quit(1)
		return
	sequence.custom_step(0.01)
	_check_lit(rig, 1, "Dusk")
	sequence.custom_step(Lighting.SWITCH_INTERVAL)
	_check_lit(rig, 2, "Stagger")
	clock.skip_to_dawn()
	_check(not sequence.is_valid(), "Waiting until dawn must cancel delayed switches")
	_check_lit(rig, 0, "Skipped dawn")
	_check_lit(hangar_lights, 0, "Hangar at skipped dawn")
	clock._process(4.1)
	rig._sequence.custom_step(1.0)
	hangar_lights._sequence.custom_step(1.0)
	_check_lit(hangar_lights, 4, "Hangar at night")
	var late := _spawn(root, 2)
	await process_frame
	_check_lit(rig, 4, "Night")
	_check(late._lights.size() == 4, "Towers added at night must mount the lamps")
	_check_lit(late, 4, "Spawn at night")
	_check_emission(backdrop, false, "Title during gameplay night")
	_check(home._lights.is_empty() and not home.get_node("Beacon").visible, "Home is not an upgrade stop")
	_check(backdrop._lights.is_empty() and not backdrop.get_node("Beacon").visible, "Run clock leaked into title")
	clock._process(3.9)
	_check(late.get_node("../OutpostVisual/ServiceWorks").material_override == paint,
			"Spawned towers should share one light palette")
	_check(paint.get_shader_parameter(&"tower_sand") == Vector3.ZERO
			and paint.get_shader_parameter(&"tower_daylight") == Vector3.ZERO
			and paint.get_shader_parameter(&"tower_power") > power, "Incorrect midnight lighting")
	_check(menu_paint.get_shader_parameter(&"tower_sand") != Vector3.ZERO, "Gameplay darkened title")
	_check(deck.get_shader_parameter(&"tower_daylight") == Vector3.ZERO
			and deck.get_shader_parameter(&"tower_power") > power, "Solis retained daylight at midnight")
	clock._process(4.1)
	_check_lit(rig, 0, "Natural dawn")
	_check_lit(hangar_lights, 0, "Hangar at dawn")
	_check_lit(late, 0, "Natural dawn after spawning at night")
	if not _failed:
		print("Tower lighting verification passed.")
	quit(1 if _failed else 0)
