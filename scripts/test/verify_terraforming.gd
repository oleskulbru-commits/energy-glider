extends SceneTree

## Run with --headless --fixed-fps 60 --script res://scripts/test/verify_terraforming.gd
## Stream real campaign tiles, including a return after eviction.
const Main := preload("res://scenes/main.tscn")
const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")
const Site := preload("res://scripts/test/terraforming/site.gd")
const AudioTeardown := preload("res://scripts/test/audio_teardown.gd")
# Former forest tiles on both Dunes visits for this seed, including all three layouts.
const DUNE_TILES := [Vector2i(-7, -1), Vector2i(-563, -1), Vector2i(-618, 0), Vector2i(-659, 0)]
var ground: Campaign
var world: Node3D
var failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failed = true
		push_error(message)


func _run() -> void:
	var main := Main.instantiate()
	world = main.get_node("SubViewport/GameWorld")
	ground = world.get_node("TerrainManager")
	# Fix the itinerary without changing a player's saved world seed.
	ground.world_seed = 7241
	ground._plan_route()
	ground._staged = true
	root.add_child(main)
	current_scene = main
	var preview := world.get_node("CampaignPreview")
	var deadline := Time.get_ticks_msec() + 60000
	while not preview.director.startup_complete or ground.spawn_progress() < 1.0:
		if Time.get_ticks_msec() > deadline:
			_check(false, "Campaign startup timed out")
			break
		await process_frame
		OS.delay_msec(5)
	paused = true
	var track := Node3D.new()
	world.add_child(track)
	ground.set_track_node(track)
	for key: Vector2i in DUNE_TILES:
		var chunk := await _stream(track, ground, key)
		if chunk:
			_check(ground.region_at_x(track.position.x) == null, "Expected Dunes at %s" % key)
			_check(not chunk.has_node("Terraforming"), "Unexpected landmark in Dunes at %s" % key)
	var by_kind := {}
	var returns := {}
	for terrain in ground.regions:
		var kind := ""
		if terrain is Campaign.Badlands:
			kind = "Conservatory"
		elif terrain is Campaign.Fractures:
			kind = "Exposed service vaults"
		elif terrain is Campaign.Canyons:
			kind = "Canyon waterworks"
		elif terrain is Campaign.Salt:
			kind = "Evaporation fields"
		if kind.is_empty():
			_check(terrain.remnants.tiles.is_empty(), "Landmark in the wrong biome")
			continue
		if not by_kind.has(kind):
			by_kind[kind] = []
		var previous := -INF
		for key: Vector2i in terrain.remnants.tiles:
			var order: Campaign.Terraforming.Order = terrain.remnants.tiles[key]
			if terrain is Campaign.Canyons or terrain is Campaign.Salt:
				_check(-order.target.x - previous >= Campaign.Terraforming.WATERWORKS_SPACING, "Waterworks crowded together")
				previous = -order.target.x
				var position := order.target - Vector2(terrain.world_stretch.origin_m, 0)
				_check(Campaign.Terraforming._clear(position, ground.corridors, Campaign.Terraforming.WATERWORKS_RADIUS),
						"Waterworks on a tower exit")
			var styles: Array = by_kind[kind]
			_check(styles.is_empty() or styles.back() != order.style, "Repeated variant at %d" % order.tower)
			styles.append(order.style)
			if styles.size() % 3 == 0:
				var trio := styles.slice(-3)
				trio.sort()
				_check(trio == [0, 1, 2], "Missing %s variation in %s" % [kind, styles])
			if styles.size() <= 3:
				var sample := await _visit(track, terrain, key, kind)
				if not returns.has(kind) and not sample.is_empty():
					returns[kind] = [terrain, key, sample]
	for kind: String in by_kind:
		# The first short Salt Flats visit has no free shore on this seed.
		var minimum := 2 if kind == "Evaporation fields" else 3
		_check(by_kind[kind].size() >= minimum, "Missing %s variants" % kind)
	_check(by_kind.size() == 4, "Expected four landmark families")
	for kind: String in returns:
		var first: Array = returns[kind]
		_check(not first[0]._active_chunks.has(first[1]), "%s tile never unloaded" % kind)
		if first[0] is Campaign.Salt:
			_check(first[0].ponds.is_empty(), "Pond reflection retained after unloading")
		elif first[0] is Campaign.Canyons:
			_check(first[0]._reservoirs.is_empty(), "Reservoir retained after unloading")
		var again := await _visit(track, first[0], first[1], kind)
		_check(again == first[2], "%s changed after eviction" % kind)
	_check(await AudioTeardown.new().unload_scene(self), "Campaign teardown")
	print("Terraforming ", "failed" if failed else "passed", " ", by_kind)
	quit(1 if failed else 0)


func _stream(track: Node3D, terrain: TerrainManager, key: Vector2i) -> Node3D:
	var center := (Vector2(key) + Vector2.ONE * 0.5) * ChunkBuilder.CHUNK_SIZE
	track.global_position = terrain.to_global(Vector3(center.x, 12.0, center.y))
	ground.ensure_loaded_at(track.global_position)
	var deadline := Time.get_ticks_msec() + 60000
	while not terrain._active_chunks.has(key) or ground.spawn_progress() < 1.0:
		if Time.get_ticks_msec() > deadline:
			_check(false, "Streaming timed out in %s at %s" % [terrain.name, key])
			return null
		await process_frame
		OS.delay_msec(5)
	return terrain._active_chunks[key]


func _visit(track: Node3D, terrain: Campaign.Ground, key: Vector2i, kind: String) -> Array:
	var order: Campaign.Terraforming.Order = terrain.remnants.tiles[key]
	var chunk := await _stream(track, terrain, key)
	if not chunk:
		return []
	var site := chunk.get_node_or_null("Terraforming") as Node3D
	var water := terrain is Campaign.Canyons or terrain is Campaign.Salt
	var batch := Site.MINERALS if water else kind
	_check(site != null and site.has_node(batch), "Missing %s at %s" % [kind, key])
	if not site or not site.has_node(batch):
		return []
	var mesh := site.get_node(batch) as MeshInstance3D
	var wind := site.get_node_or_null("Wind at the break") as Site.Wind
	_check(wind != null and not wind.sockets.is_empty(), "Missing wind sockets on " + kind)
	var fittings := site.get_node("Service steel" if water else kind) as MeshInstance3D
	var finish := fittings.material_override as ShaderMaterial
	var age: float = finish.get_shader_parameter(&"age")
	_check(age >= 0.32 and age <= 0.93, "Weathering out of range on " + kind)
	_check(site.get_meta("variation") == order.style, "Mismatched landmark style")
	_check(site.find_children("*", "CollisionObject3D", true, false).is_empty(), "Unexpected collision")
	for child in site.get_children():
		if child is Label3D:
			_check(absf(1.0 / child.pixel_size / Site.Density.PROP - 1.0) < Site.Density.UV_TOLERANCE,
					"Stencil density on " + kind)
		elif child is MeshInstance3D and child.name != Site.SAND:
			var material := child.material_override as ShaderMaterial
			var field := material.get_shader_parameter(&"light_field") as ImageTexture3D
			_check(field != null and field.get_depth() > 1, "Missing light bake for " + kind)
			_check(material.get_shader_parameter(&"works_sky") is Vector3, "Missing clock on " + kind)
			if terrain is Campaign.Salt and order.style != 2:
				_check(material.get_shader_parameter(&"has_gates") == true, "Missing sluice light offsets")
	if water:
		var saline := terrain is Campaign.Salt
		var minerals := mesh.material_override as ShaderMaterial
		_check(minerals.get_shader_parameter("saline") == saline, "Wrong mineral surface")
		_check(site.has_node("Service steel"), "Missing waterworks fittings")
		_check(Vector2(site.position.x, site.position.z).is_equal_approx(order.target), "Wrong owner tile")
		if saline:
			_check(terrain.ponds.count(minerals) == 1, "Missing or duplicate brine registration")
		else:
			var mark := site.global_position + Vector3.UP * float(minerals.get_shader_parameter(&"waterline"))
			var levels: PackedVector3Array = terrain._surface.get_shader_parameter(&"former_reservoirs")
			_check(levels.has(mark) and terrain._reservoirs.size() == terrain._surface.get_shader_parameter(&"reservoir_count"),
					"Missing or misplaced reservoir on canyon bank")
			var labels := site.find_children("*", "Label3D", true, false)
			_check(not labels.is_empty(), "Missing Canyon sign")
			for sign in labels:
				_check(sign.text == ("SPILLWAY" if order.style == 2 else "INTAKE"), "Unexpected numbering")
			if order.style == Campaign.Terraforming.Reservoir.SPILLWAY:
				_check_spillway(terrain, order.target)
	var p := site.global_position
	var support := ground.sample_height(p.x, p.z)
	var clearance := p.y - support
	print(kind, " tower ", order.tower, " v", order.style, " at ", p, " clearance ", clearance)
	if terrain is Campaign.Fractures:
		var depth: float = terrain.lip_height(site.position.x, site.position.z) - support
		_check(depth > Campaign.Fractures.OPEN_DROP, "Utility span over solid ground")
	elif terrain is Campaign.Salt:
		_check(absf(clearance) < 0.1, "Evaporation field detached from pan")
	else:
		_check(absf(clearance) < 4.5 and site.has_node("Windblown sand"), "Ungrounded landmark")
	return [site.global_transform, mesh.mesh.get_aabb(), site.get_meta("variation"), age,
			hash(mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX])]


func _check_spillway(terrain: Campaign.Canyons, center: Vector2) -> void:
	# Replay the obstructing outcrop and a cliff toe in the second bay.
	# The same test must work from either bank, regardless of tile ownership.
	var scatter := terrain._new_scatter()
	for side: float in [-1.0,1.0]:
		var rock := Vector3(center.x+29.46,0,center.y+side*63.51)
		scatter._add(terrain.Rocks.OUTCROP+3,Transform3D(Basis.IDENTITY,rock))
		var bank := Vector3(center.x+38.0,0,center.y+side*78.0)
		scatter._add(terrain.CliffRocks.FIRST+4,Transform3D(Basis.IDENTITY,bank))
	_check(scatter._batches.is_empty(), "Rock placement blocks a spillway grating")
	var outside := Vector3(center.x+110.0,0,center.y+63.51)
	scatter._add(terrain.Rocks.OUTCROP,Transform3D(Basis.IDENTITY,outside))
	_check(not scatter._batches.is_empty(), "Spillway cleared unrelated canyon rocks")
