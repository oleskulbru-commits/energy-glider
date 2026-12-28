extends Node3D

const Mirage := preload("res://scripts/world/false_reflection.gd")
const Jump := TerrainManager.JumpDune
const FIRST := Vector2(2500, 4000)
const GAP := Vector2(5000, 9000)
const RAMP_END := Jump.APPROACH + Jump.LENGTH + Jump.BACK
const ANNOUNCE := 1500.0

@onready var terrain: TerrainManager = $"../TerrainManager"
@onready var director: EonDirector = $"../EonDirector"
@onready var rider: GliderPlayer = $"../PlayerRig/Glider"
@onready var sand := $"../QuicksandField"

class Site:
	var center: Vector2
	var trial: int
	var consumed := false

var sites: Array[Site] = []
var cursor := 0
var live: Mirage


func _ready() -> void:
	director.attempt_started.connect(_begin_recovery)
	director.eon_collected.connect(_end_recovery)
	set_process(false)


func _begin_recovery() -> void:
	if not director.is_rescuing_eon():
		return
	_clear_trial()
	if sites.is_empty():
		sites = plan(terrain, sand.sites.values())
	cursor = 0
	set_process(true)


func _clear_trial() -> void:
	if is_instance_valid(live):
		live.hide()
		live.queue_free()
	live = null


func _end_recovery() -> void:
	_clear_trial()
	set_process(false)


func _consume(_choice: int, site: Site) -> void:
	site.consumed = true
	cursor += 1


func trial_active() -> bool:
	return is_instance_valid(live) or is_instance_valid(terrain.jump_dune) or rider.is_great_jump_active()


func _process(_delta: float) -> void:
	if not director.is_rescuing_eon() or rider.is_run_ended():
		_end_recovery()
		return
	if is_instance_valid(live) and live.selected_index >= 0:
		return # Let the result, ribbons and fireworks finish.
	var pos := rider.global_position
	while cursor < sites.size():
		var site := sites[cursor]
		var ahead := pos.x - site.center.x
		if site.consumed or ahead < -Mirage.LOCK_DISTANCE:
			# Passing a site only advances this attempt's cursor.
			_clear_trial()
			cursor += 1
			continue
		var side := absf(pos.z - site.center.y)
		var lateral := minf(side, absf(side - Mirage.SPACING))
		if Vector2(ahead, lateral).length() > ANNOUNCE or not Jump.has_clearance(director, site.center.x):
			return
		# Keep advancing past missed sites, but never announce one during a storm.
		if GliderPlayer.Sandstorm.at(rider) != null or $"../RiftField".crossing():
			return
		if not is_instance_valid(live) and not rider.freeze and rider.is_piloted():
			live = Mirage.new()
			live.trial = site.trial
			live.center = site.center
			live.selected.connect(_consume.bind(site), CONNECT_ONE_SHOT)
			add_child(live)
		return


# Work in metres west of home. Keep all three lanes clear through the back
# of the ramp. Bonus towers are at least 900 m off the main route.
static func plan(world: TerrainManager, holes: Array) -> Array[Site]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([world.world_seed, "mirage_sites"])
	var blocked: Array[Vector2] = []
	var towers := LevelRun.tower_x_offsets_from_origin()
	for i in towers.size():
		var west := -towers[i]
		if BossDirector.is_boss_tower(i + 1):
			blocked.append(Vector2(west - Jump.MIN_RECOVERY_DISTANCE, west + 350.0))
		else:
			blocked.append(Vector2(west - RAMP_END - 120.0, west + 160.0))
	# Prefer a clear approach as well. In tight corridors allow a sinkhole
	# between lanes, but never underneath a formation or any possible ramp.
	var fallback := blocked.duplicate()
	for hole in holes:
		var west: float = world.run_origin.x - hole.center.x
		var margin: float = hole.radius + 35.0
		blocked.append(Vector2(west - RAMP_END - margin, west + margin))
		fallback.append(Vector2(west - RAMP_END - margin, west - Jump.APPROACH + margin))
		fallback.append(Vector2(west - margin, west + margin))
	fallback.sort_custom(func(a: Vector2, b: Vector2): return a.x < b.x)
	blocked.sort_custom(func(a: Vector2, b: Vector2): return a.x < b.x)
	var result: Array[Site] = []
	var bag: Array[int] = []
	var window := FIRST
	var limit := LevelRun.journey_length_m() - Jump.MIN_RECOVERY_DISTANCE
	while window.x < limit:
		var span := Vector2(window.x, minf(window.y, limit))
		var ranges := _open_ranges(span, blocked)
		var between_lanes := ranges.is_empty()
		if between_lanes:
			ranges = _open_ranges(span, fallback)
		if ranges.is_empty():
			# Never squeeze the jump into a blocked corridor.
			window = Vector2(window.y, window.y + 500.0)
			continue
		var site := Site.new()
		site.center = _choose_site(world, ranges, rng)
		if between_lanes:
			for hole in holes:
				var ahead: float = site.center.x - hole.center.x
				if ahead > 0.0 and ahead < Jump.APPROACH:
					var side := signf(hole.center.y - world.run_origin.y)
					site.center.y = hole.center.y - side * Mirage.SPACING * 0.5
		if bag.is_empty():
			for kind in Mirage.Trial.size():
				bag.append(kind)
			for i in range(bag.size() - 1, 0, -1):
				var j := rng.randi_range(0, i)
				var swap := bag[i]
				bag[i] = bag[j]
				bag[j] = swap
			if not result.is_empty() and bag.back() == result.back().trial:
				bag.push_front(bag.pop_back())
		site.trial = bag.pop_back()
		result.append(site)
		var distance := world.run_origin.x - site.center.x
		window = GAP + Vector2.ONE * distance
	return result


static func _open_ranges(window: Vector2, blocked: Array[Vector2]) -> Array[Vector2]:
	var ranges: Array[Vector2] = []
	var start := window.x
	for gap in blocked:
		if gap.x >= window.y:
			break
		if gap.x > start:
			ranges.append(Vector2(start, gap.x))
		start = maxf(start, gap.y)
	if start < window.y:
		ranges.append(Vector2(start, window.y))
	return ranges


static func _choose_site(world: TerrainManager, ranges: Array[Vector2], rng: RandomNumberGenerator) -> Vector2:
	var best := INF
	var chosen := Vector2.ZERO
	var available := 0.0
	for span in ranges:
		available += span.y - span.x
	for candidate in 5:
		var offset := rng.randf() * available
		var west := ranges[0].x
		for span in ranges:
			west = span.x + offset
			if west <= span.y:
				break
			offset -= span.y - span.x
		var point := world.run_origin + Vector2(-west, rng.randf_range(-90.0, 90.0))
		var score := 0.0
		for lane in range(-1, 2):
			var z := point.y + lane * Mirage.SPACING
			var base := world.sample_height(point.x, z)
			for ahead in [150.0, 300.0, 500.0]:
				score += maxf(0.0, world.sample_height(point.x + ahead, z) - base)
			score += absf(world.sample_height(point.x - Jump.APPROACH, z) - base) * 0.25
		if score < best:
			best = score
			chosen = point
	return chosen
