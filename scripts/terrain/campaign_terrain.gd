extends TerrainManager

## One world, one run origin, one player and one stream of combat encounters.
## Each specialist builder works in its own local grid under this node.
const Recipe := preload("res://scripts/game/campaign_biomes.gd")
const DuneSurface := preload("res://scripts/materials/dune_surface.gd")
const Band := preload("res://scripts/terrain/campaign_band.gd")
const World := Band.World
const Biome := World.Spec.Biome
# The hangar starts just west of x = 0, directly on the z = 0 tile seam.
# Include the first streaming window for either steering direction.
const HOME_WIDTH := 2 * LOAD_RADIUS + 1
const HOME_WINDOW := Rect2i(-LOAD_RADIUS - 1, -LOAD_RADIUS - 1, HOME_WIDTH, HOME_WIDTH + 1)
# At a Canyon row change the nearest retiring edge is still 500 m away,
# beyond the 486 m terrain fade even with the follow camera pulled back.
const ROW_MARGIN_M := 12.0
const Ground := preload("res://scripts/test/badlands_terrain.gd")
const Badlands := preload("res://scripts/test/badlands_combat_terrain.gd")
const Canyons := preload("res://scripts/test/procedural_canyons_terrain.gd")
const Salt := preload("res://scripts/test/salt_flats_combat_terrain.gd")
const Fractures := preload("res://scripts/test/fractured_combat_terrain.gd")
const BUILDERS := {
	Biome.BADLANDS: Badlands,
	Biome.CANYONS: Canyons,
	Biome.SALT_FLATS: Salt,
	Biome.FRACTURED_WASTELAND: Fractures,
}

@export var biomes: Recipe
var plan: World.Plan
var transitions := PackedFloat64Array()
var regions: Array[Ground] = []
var _columns: Dictionary[int, Ground] = {}
var crossings: Array[Band.Crossing] = []
var _dune_joins: Array[Band.Crossing] = []
var _dune_profiles: Array[Band.DuneProfile] = []
var _dune_material: ShaderMaterial
var _fault_edges := PackedFloat64Array()
var _fog_environment: Environment
var _sky_tint: float
var _staged := false
var _stream_row := 0


## Called by the loadout screen while the world is still off the scene tree.
## Resolve the seed once, before any survey samples the campaign's dune slabs.
func stage_launch(loader: Thread, tree: SceneTree) -> void:
	assert(not is_inside_tree() and not _staged)
	_apply_session_seed()
	LevelRunScript.ensure(world_seed)
	_staged = true
	_plan_route()
	if regions.is_empty():
		return
	if loader.start(_survey_regions) != OK:
		_survey_regions()
		return
	# Rock kits access ArrayMesh and collision data, so keep them on the
	# main thread. Spread visits across frames while the CPU survey runs.
	for ground in regions:
		if ground is Badlands or ground is Canyons:
			await tree.process_frame
			ground.prepare_rocks()
	while loader.is_alive():
		await tree.process_frame
	loader.wait_to_finish()


func _apply_session_seed() -> void:
	if not _staged:
		super()


func _new_world_seed(previous: int) -> int:
	var candidate := super(previous)
	if previous >= 0 and biomes and biomes.randomize_layout:
		# A custom recipe may have only one possible order or allocation.
		# Never let it block a new game.
		for attempt in 16:
			if biomes.layout_changed(previous, candidate):
				break
			candidate = super(previous)
	return candidate


func _make_height_sampler() -> DuneHeight:
	return Band.Dunes.new(world_seed, _dune_joins, _dune_profiles)


func _prewarm_height_cache() -> void:
	# Direct scene launches, restarts and the transition browser have no lobby.
	if not _staged:
		_plan_route()
	super._prewarm_height_cache()


func _plan_route() -> void:
	if biomes:
		plan = biomes.build(world_seed)
		if plan:
			_prepare_regions()
		else:
			push_warning("Invalid campaign itinerary. Start with Dunes and assign up to 40 towers. Using dunes.")


func _prepare_regions() -> void:
	var start := 0.0
	var entry: Band.Crossing
	# All visits use the same seed and sand resolution. Generate the seamless
	# erosion map once, including for visits beyond the first 16 towers.
	var erosion: NoiseTexture2D
	if stream_chunks and sand_material is StandardMaterial3D:
		erosion = Ground.make_weathering_mask(world_seed, sand_material.albedo_texture)
	for visit in plan.stretches:
		var finish := Band.boundary_after(visit)
		var departure: Band.Crossing
		if visit.following >= 0:
			departure = Band.Crossing.new(visit, finish)
			if visit.following != visit.biome:
				transitions.append(finish)
				crossings.append(departure)
				if visit.biome == Biome.FRACTURED_WASTELAND or visit.following == Biome.FRACTURED_WASTELAND:
					_fault_edges.append(departure.x)
				if visit.biome == Biome.DUNES or visit.following == Biome.DUNES:
					_dune_joins.append(departure)
		if visit.biome == Biome.DUNES:
			if visit.regions:
				_dune_profiles.append(Band.DuneProfile.new(Band.new(visit, start, finish).layout))
		else:
			var band := Band.new(visit, start, finish)
			band.entry = entry
			band.departure = departure
			var ground: Ground = BUILDERS[visit.biome].new()
			ground.name = "%s_%02d" % [Biome.keys()[visit.biome], visit.legs[0].tower]
			ground.position.x = -band.anchor_m
			ground.campaign_band = band
			ground.world_stretch = band.layout
			ground.world_seed = world_seed
			ground.sand_material = sand_material
			ground.weathering_mask = erosion
			ground.stream_chunks = stream_chunks
			if ground is Badlands:
				ground.width_scale = 0.75
			regions.append(ground)
			for col in range(roundi(-finish / CHUNK_SIZE), roundi(-start / CHUNK_SIZE)):
				_columns[col] = ground
		entry = departure
		start = finish

	if not _staged:
		_survey_regions()
	for ground in regions:
		add_child(ground, false, Node.INTERNAL_MODE_BACK)


func _survey_regions() -> void:
	# Survey the longest Badlands stretch alongside the other visits. Only
	# CPU data is built here. The menu joins us before mounting the world.
	var longest: Badlands
	for ground in regions:
		if ground is Badlands and (not longest or ground.world_stretch.length_m > longest.world_stretch.length_m):
			longest = ground
	var survey := Thread.new()
	if longest and OS.get_processor_count() >= 4:
		survey.start(_survey_badlands.bind(longest.campaign_band))
	for ground in regions:
		if ground is Badlands and (ground != longest or not survey.is_started()):
			ground.course = _survey_badlands(ground.campaign_band)
		elif ground is Fractures and stream_chunks:
			ground.prepare_ranges()
	if survey.is_started():
		longest.course = survey.wait_to_finish()


static func _survey_badlands(band: Band) -> Badlands.Field.Course:
	return Badlands.Field.new(band.layout.seed_value, null, band.layout, band).course


func crossing_at(x: float) -> Band.Crossing:
	for edge in crossings:
		if absf(edge.x - x) < Band.Crossing.RADIUS:
			return edge
	return null


func region_at_x(x: float) -> Ground:
	return _columns.get(floori(x / CHUNK_SIZE))


func formation_clearance_at(world_x: float) -> FormationClearance:
	var region := region_at_x(world_x)
	return region.formation_clearance_at(world_x) if region else null


func sample_height(x: float, z: float) -> float:
	var ground := region_at_x(x)
	if ground:
		return ground.sample_height(x - ground.position.x, z)
	return super.sample_height(x, z)


func sample_normal(x: float, z: float, epsilon := 1.0) -> Vector3:
	var ground := region_at_x(x)
	if ground:
		return ground.sample_normal(x - ground.position.x, z, epsilon)
	return super.sample_normal(x, z, epsilon)


func _request_initial_chunks() -> void:
	if sand_material is StandardMaterial3D:
		var dunes := DuneSurface.new(sand_material, world_seed)
		sand_material = dunes.sand
		_dune_material = dunes.material
		if not crossings.is_empty():
			_bind_deposits(_dune_material)
			for region in regions:
				_bind_deposits(region._surface)
	if not home_hangar:
		super._request_initial_chunks()
		return
	for x in range(HOME_WINDOW.position.x, HOME_WINDOW.end.x):
		for z in range(HOME_WINDOW.position.y, HOME_WINDOW.end.y):
			_request_chunk(Vector2i(x, z))


## Only the initial launch needs the full window. Checkpoints and editor jumps
## keep the smaller, player-relative spawn check.
func launch_progress() -> float:
	if not home_hangar or not stream_chunks:
		return spawn_progress()
	return _window_progress(HOME_WINDOW)


# Reuse the biome scans for the material that crosses each boundary.
# Fractured bedrock is already part of the Dunes surface.
func _bind_deposits(surface: ShaderMaterial) -> void:
	surface.set_shader_parameter("drift_rock", Badlands.SANDSTONE_TILES.crust_color)
	surface.set_shader_parameter("drift_rock_surface", Badlands.SANDSTONE_TILES.crust)
	surface.set_shader_parameter("drift_gravel", Canyons.CANYON_TILES.scree_color)
	surface.set_shader_parameter("drift_gravel_surface", Canyons.CANYON_TILES.scree_surface)
	surface.set_shader_parameter("drift_salt", Salt.TILES.salt_color)
	surface.set_shader_parameter("drift_salt_surface", Salt.TILES.salt_surface)


func _finalize_mesh(payload: Dictionary) -> Node3D:
	var chunk := super._finalize_mesh(payload)
	if _dune_material:
		var surface := chunk.get_child(0) as MeshInstance3D
		surface.material_override = _dune_material
		var center: float = (payload.chunk_key.x + 0.5) * CHUNK_SIZE
		for edge in _dune_joins:
			if absf(center - edge.x) < CHUNK_SIZE:
				surface.set_instance_shader_parameter("crossing", edge.parameters())
				break
	return chunk


func _request_chunk(key: Vector2i) -> void:
	# The resident window below requests all non-dune chunks. Never overlay
	# them with an ordinary campaign floor, even during a respawn.
	if not _columns.has(key.x):
		super._request_chunk(key)


# Fault dust has its own depth model. While a join is visible, use the clock's
# fog colour on both sides, without a view-dependent sky tint on just one.
func _sync_crossing_fog(x: float) -> void:
	var distance := INF
	for edge in _fault_edges:
		distance = minf(distance, absf(x - edge))
	var tint := smoothstep(4.0 * CHUNK_SIZE, 5.0 * CHUNK_SIZE, distance)
	if tint >= 1.0:
		_restore_fog()
		return
	if not _fog_environment:
		_fog_environment = get_world_3d().environment
		if not _fog_environment:
			return
		_sky_tint = _fog_environment.fog_aerial_perspective
	var target := _sky_tint * tint
	if not is_equal_approx(_fog_environment.fog_aerial_perspective, target):
		_fog_environment.fog_aerial_perspective = target


func _restore_fog() -> void:
	if _fog_environment:
		_fog_environment.fog_aerial_perspective = _sky_tint
		_fog_environment = null


func _exit_tree() -> void:
	_restore_fog()
	super._exit_tree()


func _stream_center(track: Vector3) -> Vector2i:
	# The rider often follows z = 0. Keep a small overlap on both sides of
	# each seam so a steering correction won't rebuild an entire outer row.
	# Always use the true cell for collision, spawn checks and forward travel.
	var cell := _world_to_chunk(track)
	var middle := (_stream_row + 0.5) * CHUNK_SIZE
	if absf(track.z - middle) > CHUNK_SIZE * 0.5 + ROW_MARGIN_M:
		_stream_row = cell.y
	return Vector2i(cell.x, _stream_row)


func _update_streaming() -> void:
	var track := _get_track_position()
	# Sync before DistantDunes samples the environment for the fault materials.
	_sync_crossing_fog(track.x)
	super._update_streaming()
	var center := _stream_center(track)
	var corner := center - Vector2i(4, 3)
	var near_region := 0.0
	var near_fractures := 0.0
	var canyon_reach := 0.0
	for region in regions:
		var band := region.campaign_band
		var outside := maxf(track.x + band.east_m, -track.x - band.west_m)
		var proximity := 1.0 - smoothstep(CHUNK_SIZE, CHUNK_SIZE * 3.0, outside)
		near_region = maxf(near_region, proximity)
		var local := corner.x + roundi(band.anchor_m / CHUNK_SIZE)
		var first := maxi(local, band.first_column)
		var end := mini(local + 7, band.end_column)
		if end > first:
			region.stream_window(Rect2i(first, corner.y, end - first, 7))
		elif region._resident.has_area() or not region._pending_chunks.is_empty():
			region.stream_window(Rect2i())
		if region is Canyons:
			# The coarse canyon includes the wash. Keep the distant dune
			# plane underneath it without lowering a neighbouring biome.
			canyon_reach = maxf(canyon_reach, minf(-outside - DistantDunes.CELL_M, 1700.0))
		if region is Fractures and _distant_dunes:
			near_fractures = maxf(near_fractures, proximity)
			if region.update_ranges(track - region.position, _distant_dunes):
				region.set_haze(_distant_dunes._fog_color, _distant_dunes._fog_density)
				var sun := get_node_or_null("../Sun") as DirectionalLight3D
				if sun:
					region.set_fault_sun(sun.global_basis.z)
	if _distant_dunes:
		# Lower the far mesh inside the streamed terrain so it cannot cap
		# chasms or peek through the lake bed. Stay within the loaded grid.
		var horizon := _distant_dunes.material_override as ShaderMaterial
		var radius := (CHUNK_SIZE * LOAD_RADIUS - DistantDunes.CELL_M) * near_region
		horizon.set_shader_parameter("resident_basin", Vector4(track.x, track.z, maxf(radius, canyon_reach), radius))
		horizon.set_shader_parameter("resident_floor", lerpf(-6.0, -Fractures.Slabs.WALL_DEPTH, near_fractures))


func chunk_at(key: Vector2i) -> Node3D:
	var region: Ground = _columns.get(key.x)
	if not region:
		return _active_chunks.get(key)
	key.x += roundi(region.campaign_band.anchor_m / CHUNK_SIZE)
	return region._active_chunks.get(key)


func spawn_progress() -> float:
	if not stream_chunks:
		return 1.0
	var center := _world_to_chunk(_get_track_position())
	return _window_progress(Rect2i(center - Vector2i.ONE, Vector2i(3, 3)))


func _window_progress(window: Rect2i) -> float:
	var ready_count := 0
	for x in range(window.position.x, window.end.x):
		for z in range(window.position.y, window.end.y):
			var chunk := chunk_at(Vector2i(x, z))
			if chunk and not chunk.get_meta("collision_pending", true):
				ready_count += 1
	return float(ready_count) / window.get_area()
