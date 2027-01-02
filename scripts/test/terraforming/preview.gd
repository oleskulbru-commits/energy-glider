extends Node3D

## F6 only. 1–4 switch sites, V cycles variations, Space changes angles.
## R rerolls site detail on the same terrain. RMB + WASD/QE flies.
enum Landmark { BIODOME, UTILITIES, CANYONS, SALT_FLATS }
const BIOMES := [
	preload("res://scripts/test/badlands_combat_terrain.gd"),
	preload("res://scripts/test/fractured_combat_terrain.gd"),
	preload("res://scripts/test/procedural_canyons_terrain.gd"),
	preload("res://scripts/test/salt_flats_combat_terrain.gd")
]
const Site := preload("res://scripts/test/terraforming/site.gd")
const Utilities := preload("res://scripts/test/terraforming/utilities.gd")
const BUILDERS := [
	preload("res://scripts/test/terraforming/biodome.gd"),
	Utilities,
	preload("res://scripts/test/terraforming/canyon_waterworks.gd"),
	preload("res://scripts/test/terraforming/evaporation_fields.gd")
]
const VARIATIONS := [
	["Ruptured biosphere", "Exposed frame", "Sunken dome"],
	["Water main", "Heat exchanger", "Cable vault"],
	["Breached dam", "Reservoir intake", "Dry spillway"],
	["Evaporation ponds", "Brine channels", "Crusted reservoir"]
]
const SITES := [Vector3(-2946, 3.09, 160), Vector3(-2714, 23, 50),
		Vector3(-6150, 8, -5), Vector3(-6270, 8, 0)]
const HEADINGS := [0.0, Utilities.HEADING, PI / 2.0, PI / 2.0]
const HOURS := [68.0, 97.0, 26.0, 62.0]
const TITLES := ["COLLAPSED BIODOME", "SEVERED UTILITIES", "CANYON WATERWORKS", "EVAPORATION FIELDS"]
const VIEWS := [
	[[Vector3(44, 9, 74), Vector3(0, 12.6, 1), 37.0],
	 [Vector3(-11, 4, 49), Vector3(0, 9, 18), 58.0]],
	[[Vector3(1.3, 6.4, 13.2), Vector3(1.4, -5.15, 0), 62.0],
	 [Vector3(4.5, -0.15, 8), Vector3(-3.5, -5.46, 0.4), 54.0],
	 [Vector3(-1.25, 3.7, 13.75), Vector3(2, -4.75, 0), 63.0],
	 [Vector3(1, 7.6, 18), Vector3(1, -2.65, 0), 66.0]],
	[[Vector3(26, 13, 124), Vector3(0, 24, 0), 53.0],
	 [Vector3(3, 4, 53), Vector3(54, 16, -5), 47.0],
	 [Vector3(59, 72, 88), Vector3(-4, 17, 0), 58.0]],
	[[Vector3(-76, 64, 121), Vector3(0, 0, 0), 54.0],
	 [Vector3(-5, 3.5, 54), Vector3(23, 2.0, 28), 59.0],
	 [Vector3(15, 158, 29), Vector3(0, 0, 0), 72.0],
	 [Vector3(-9, 8, 83), Vector3(-38, 2.5, 32), 49.0]]
]

@export_enum("Collapsed Biodome", "Severed Utilities", "Canyon Waterworks", "Evaporation Fields") var site := 0
@export_range(1, 3) var variation := 1
var ground_tiles: Dictionary[Vector2i, Site.Drifts.Tile] = {}
var detail_seed := 0
var angle := 0
var camera := Camera3D.new()
var terrain: TerrainManager
var clock := DayNightCycle.new()
var sun := DirectionalLight3D.new()
var world := WorldEnvironment.new()
var landmark: Node3D
var ready_to_view := false
var curtain := ColorRect.new()
var caption := Label.new()
var fade: Tween


func _ready() -> void:
	get_viewport().use_taa = true
	camera.far = 5200
	camera.near = 0.09
	camera.name = "Survey"
	add_child(camera)
	camera.make_current()
	world.name = "WorldEnvironment"
	world.environment = preload("res://assets/environment/game_world_env.tres").duplicate(true)
	add_child(world)
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.85
	sun.directional_shadow_max_distance = 205.0
	add_child(sun)
	clock.name = "DayNightCycle"
	clock.sun_path = ^"../Sun"
	clock.world_environment_path = ^"../WorldEnvironment"
	clock.start_offset_sec = HOURS[site]
	add_child(clock)
	clock.set_process(false)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(curtain)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	curtain.color = Color("161619")
	var title := Label.new()
	curtain.add_child(title)
	title.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", preload("res://assets/fonts/Rajdhani-Bold.ttf"))
	title.add_theme_font_size_override("font_size", 38)
	title.modulate = Color("ffdfa2")
	layer.add_child(caption)
	caption.position = Vector2(32, 23)
	caption.add_theme_font_override("font", title.get_theme_font("font"))
	caption.add_theme_font_size_override("font_size", 26)
	caption.add_theme_color_override("font_shadow_color", Color.BLACK)
	caption.add_theme_constant_override("shadow_offset_y", 2)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_visit(site)


func _visit(index: int) -> void:
	ready_to_view = false
	curtain.show()
	caption.hide()
	curtain.get_child(0).text = TITLES[index] + "   /   " + VARIATIONS[index][variation - 1]
	if terrain:
		landmark.queue_free()
		landmark = null
		terrain.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	site = index
	detail_seed = 0
	frame(0)
	clock.time_normalized = HOURS[site] / clock.get_full_cycle_sec()
	clock._apply_time_visuals()
	terrain = BIOMES[site].new()
	terrain.world_seed = 7241
	terrain.name = "TerrainManager"
	terrain.sand_material = preload("res://assets/materials/sand.tres").duplicate()
	terrain.track_node_path = ^"../Survey"
	if site == Landmark.BIODOME:
		terrain.width_scale = 0.75
	elif site == Landmark.CANYONS:
		# V swaps only the structure. Prepare the common ground for the
		# spillway before streaming, including when the dam appears first.
		var at: Vector3 = SITES[site]
		terrain.remnants.reserve_spillway(Vector2(at.x,at.z))
	add_child(terrain)
	if site == Landmark.UTILITIES:
		terrain.set_haze(world.environment.fog_light_color, world.environment.fog_density)
	await get_tree().process_frame
	while not terrain.course_ready():
		await get_tree().process_frame
	await get_tree().physics_frame
	if site == Landmark.SALT_FLATS:
		terrain.add_child(preload("res://scripts/test/brine_sky.gd").new(terrain, null, [], sun))
	_snapshot_ground()
	set_variation(variation, false)
	ready_to_view = true
	curtain.hide()


# Read the site once while its chunks are resident. Changing a variation
# can then reuse the same triangles even after the camera has flown away.
func _snapshot_ground() -> void:
	ground_tiles.clear()
	if site == Landmark.UTILITIES:
		return
	var at := Vector2(SITES[site].x, SITES[site].z)
	var radius := 100.0 if site == Landmark.BIODOME else 170.0
	var fixed_width := ChunkBuilder.RENDER_VERTS_NEAR if site == Landmark.SALT_FLATS else 0
	for key: Vector2i in terrain._active_chunks:
		var area := Rect2(Vector2(key) * ChunkBuilder.CHUNK_SIZE, Vector2.ONE * ChunkBuilder.CHUNK_SIZE)
		if not area.grow(radius).has_point(at):
			continue
		var floor_mesh := terrain._active_chunks[key].get_child(0) as MeshInstance3D
		ground_tiles[key] = Site.Drifts.Tile.new(key, floor_mesh.mesh.surface_get_arrays(0), fixed_width)


func set_variation(number: int, show_label := true) -> void:
	# Regenerate just the landmark. Leave the seed, ground, sun and camera fixed.
	if landmark:
		landmark.hide()
		landmark.queue_free()
	variation = wrapi(number, 1, VARIATIONS[site].size() + 1)
	landmark = Node3D.new()
	landmark.name = VARIATIONS[site][variation - 1]
	landmark.position = SITES[site]
	add_child(landmark)
	var layout := Site.new(variation - 1, detail_seed)
	layout.bed.frame.origin = landmark.position
	layout.bed.frame.basis = Basis(Vector3.UP, HEADINGS[site])
	layout.bed.tiles = ground_tiles
	BUILDERS[site].new().build(layout)
	layout.attach(landmark, terrain.get("_surface"))
	if site == Landmark.CANYONS:
		terrain.track_reservoir(landmark, layout.waterline)
	elif site == Landmark.SALT_FLATS:
		terrain.track_pond(landmark)
	if show_label:
		if fade:
			fade.kill()
		caption.text = "%02d   /   %s" % [variation, landmark.name.to_upper()]
		caption.modulate = Color("ffdfa2")
		caption.show()
		fade = create_tween()
		fade.tween_property(caption, "modulate:a", 0.0, 0.42).set_delay(1.1)


func frame(id: int) -> void:
	angle = id
	var shot: Array = VIEWS[site][angle]
	var axes := Basis(Vector3.UP, HEADINGS[site])
	camera.position = SITES[site] + axes * shot[0]
	camera.look_at(SITES[site] + axes * shot[1])
	camera.fov = shot[2]


func _unhandled_input(event: InputEvent) -> void:
	if not ready_to_view:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode >= KEY_1 and event.keycode < KEY_1 + BUILDERS.size():
			var index: int = event.keycode - KEY_1
			if index == site:
				frame(0)
			else:
				_visit(index)
		if event.keycode == KEY_R:
			detail_seed += 1
			set_variation(variation)
		if event.keycode == KEY_V:
			set_variation(variation + 1)
		if event.keycode == KEY_SPACE:
			frame((angle + 1) % VIEWS[site].size())
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		camera.rotation.y -= event.relative.x * 0.003
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * 0.003, -1.55, 1.55)


func _process(delta: float) -> void:
	if not ready_to_view:
		return
	var direction := Vector3(
		int(Input.is_key_pressed(KEY_D)) - int(Input.is_key_pressed(KEY_A)),
		int(Input.is_key_pressed(KEY_E)) - int(Input.is_key_pressed(KEY_Q)),
		int(Input.is_key_pressed(KEY_S)) - int(Input.is_key_pressed(KEY_W)))
	var speed := 34.0 if Input.is_key_pressed(KEY_SHIFT) else 9.0
	camera.position += camera.basis * direction.limit_length() * speed * delta
