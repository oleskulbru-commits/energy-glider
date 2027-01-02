class_name CrawlerGoo
extends Node3D

## Shared by crawlers, chargers and leapers. Only grounded kills stain the sand.
const RunRandom := preload("res://scripts/game/run_random.gd")
const STAIN := preload("res://assets/vfx/effect_textures/crawler_goo.svg")
const LIQUID := preload("res://shaders/crawler_goo.gdshader")
const VfxPixels := preload("res://scripts/vfx/vfx_pixels.gd")
const VfxIntensity := preload("res://scripts/vfx/vfx_intensity.gd")
const STAIN_DIAMETER_M := 4.25
const STREAMS := 10
const HIT_STREAMS := [Vector3(-2.9, 5.5, -1.5), Vector3(4.6, 2.5, -2.2)]
const SPEEDS := [1.0, 0.77, 0.54, 0.30, 1.28]
const WIDTHS := [1.0, 0.78, 0.70, 1.15, 0.38]
const FLIGHT_SEC := 1.08
const HIT_SEC := 0.32
const SOAK_SEC := 2.8

static var _batch: MultiMesh
static var _hit_batch: MultiMesh
static var _stains: Dictionary[int, Texture2D] = {}

var _drops := MultiMeshInstance3D.new()
var _mark := make_stain()
var _pool: DebrisBudget.EffectPool
var _time := 0.0
var _diameter := 0.0
var _lifetime := 0.0


static func warmup() -> void:
	if _batch:
		return
	var mat := ShaderMaterial.new()
	mat.shader = LIQUID
	var drop := QuadMesh.new()
	drop.material = mat
	_batch = _make_batch(drop, false)
	_hit_batch = _make_batch(drop, true)


static func drop_mesh() -> Mesh:
	warmup()
	return _batch.mesh


static func make_stain() -> Decal:
	var mark := Decal.new()
	mark.normal_fade = 0.8
	mark.albedo_mix = VfxIntensity.RESIDUAL
	mark.distance_fade_enabled = true
	mark.distance_fade_begin = 28.0
	mark.distance_fade_length = 12.0
	return mark


static func stain_for(diameter_m: float) -> Texture2D:
	# Cache one mask per full spread. Growing the decal only scales its box.
	var pixels := VfxPixels.soft_size(Vector2.ONE * diameter_m).x
	if not _stains.has(pixels):
		var image := STAIN.get_image()
		image.resize(pixels, pixels, Image.INTERPOLATE_NEAREST)
		_stains[pixels] = ImageTexture.create_from_image(image)
	return _stains[pixels]


static func _make_batch(drop: QuadMesh, hit_only: bool) -> MultiMesh:
	var count := HIT_STREAMS.size() if hit_only else STREAMS
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = drop
	batch.instance_count = count * SPEEDS.size()
	# Include the falling tail from mid-leap kills.
	batch.custom_aabb = AABB(Vector3(-9, -7, -11), Vector3(18, 14, 19))
	var rng := RandomNumberGenerator.new()
	rng.seed = 1721
	for i in count:
		var spray: Vector3
		if hit_only:
			spray = HIT_STREAMS[i]
		else:
			var angle := (i + rng.randf_range(-0.35, 0.35)) * TAU / STREAMS
			spray = Vector3(sin(angle), 0.0, cos(angle)) * rng.randf_range(2.2, 5.8)
			spray.y = rng.randf_range(2.0, 7.1)
			spray.z -= 1.7
		var radius := rng.randf_range(0.115, 0.21)
		for j in SPEEDS.size():
			var v := spray.rotated(Vector3.UP, rng.randf_range(-0.09, 0.09)) * float(SPEEDS[j])
			var index := i * SPEEDS.size() + j
			batch.set_instance_transform(index, Transform3D.IDENTITY)
			batch.set_instance_custom_data(index, Color(v.x, v.y, v.z, radius * WIDTHS[j]))
	return batch


static func _acquire(parent: Node, budget: DebrisBudget, hit_only: bool) -> CrawlerGoo:
	if not budget:
		var fresh := CrawlerGoo.new()
		parent.add_child(fresh)
		return fresh
	# Leave half the pool available for kills even under sustained fire.
	var reserve := floori(budget.goo.limit * 0.5) if hit_only else 0
	var effect := budget.goo.acquire(parent, CrawlerGoo.new, reserve) as CrawlerGoo
	if effect:
		effect._pool = budget.goo
	return effect


static func _phase(enemy: SwarmPill) -> float:
	var phase := enemy.get_instance_id() + Engine.get_physics_frames() * 37
	return float(phase % 251) / 251.0


static func spawn_hit(enemy: SwarmPill, hit_dir: Vector3, size: float) -> void:
	var tree := enemy.get_tree()
	var effect := _acquire(SceneUtil.world_parent(tree), DebrisBudget.find_in_tree(tree), true)
	if not effect:
		return
	# Face the incoming shot. Use a visual phase independent of combat and loot rolls.
	var outward := -hit_dir.slide(Vector3.UP).normalized()
	# Laser ticks deliberately have no knockback direction.
	if outward.is_zero_approx():
		var camera := enemy.get_viewport().get_camera_3d()
		if camera:
			outward = (camera.global_position - enemy.hit_center()).slide(Vector3.UP).normalized()
	if outward.is_zero_approx():
		outward = Vector3.FORWARD
	var variation := _phase(enemy)
	var basis_at_hit := Basis.looking_at(outward).rotated(Vector3.UP, variation - 0.5)
	# Crawler capsules sit low between the legs. A leaper's hitbox already
	# follows its animated torso, so it needs no extra lift above the shell.
	var point := enemy.hit_center() + outward * 0.44 * size
	point.y = maxf(point.y, enemy.global_position.y + 0.83 * size)
	effect.global_transform = Transform3D(basis_at_hit, point)
	effect._mark.hide()
	effect._begin(0.59 * size, variation, true, false, 0.0)


static func spawn_leaper(
	enemy: SwarmPill, source: Vector3, terrain: TerrainManager, size: float, airborne: bool
) -> void:
	var tree := enemy.get_tree()
	var effect := _acquire(SceneUtil.world_parent(tree), DebrisBudget.find_in_tree(tree), false)
	if not effect:
		return
	var variation := _phase(enemy)
	var point := enemy.hit_center()
	var height := 0.0
	if not airborne:
		height = maxf(0.0, (point.y - enemy.global_position.y) / size)
		point.y = enemy.global_position.y
	effect._burst(point, source, null if airborne else terrain, size, variation - 0.5, variation, airborne, height)


static func spawn(
	parent: Node, budget: DebrisBudget, point: Vector3, source: Vector3,
	terrain: TerrainManager, size: float
) -> void:
	var effect := _acquire(parent, budget, false)
	if effect:
		var rotation := float(RunRandom.effects.randi() % 1024) / 1024.0 - 0.5
		var variation := float(RunRandom.effects.randi() % 1024) / 1024.0
		effect._burst(point, source, terrain, size, rotation, variation)


func _burst(
	point: Vector3, source: Vector3, terrain: TerrainManager, size: float,
	yaw: float, variation: float, airborne := false, height := 0.56
) -> void:
	var up := Vector3.UP
	var ground := point
	if terrain:
		ground.y = terrain.sample_height(point.x, point.z)
		up = terrain.sample_normal(point.x, point.z, 0.8)
	_mark.visible = terrain != null and absf(ground.y - point.y) < 1.6 * size
	if not _mark.visible:
		ground = point
		up = Vector3.UP
	var forward := (point - source).slide(up)
	if forward.length_squared() < 0.001:
		forward = TerrainQuery.basis_from_up(up).z
	var basis_at_hit := Basis.looking_at(forward, up).rotated(up, yaw)
	global_transform = Transform3D(basis_at_hit, ground)
	_begin(size, variation, false, airborne, height)


func _ready() -> void:
	set_physics_process(false)
	warmup()
	_drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_drops.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_drops.visibility_range_end = 64.0
	add_child(_drops)
	add_child(_mark)


func _begin(size: float, variation: float, hit_only := false, airborne := false, height := 0.56) -> void:
	_time = 0.0
	_lifetime = HIT_SEC if hit_only else (SOAK_SEC if _mark.visible else FLIGHT_SEC)
	_drops.multimesh = _hit_batch if hit_only else _batch
	_drops.show()
	_drops.scale = Vector3.ONE * size
	_drops.set_instance_shader_parameter(&"hit_only", hit_only)
	_drops.set_instance_shader_parameter(&"airborne", airborne)
	_drops.set_instance_shader_parameter(&"height", height)
	_drops.set_instance_shader_parameter(&"twist", variation)
	_drops.set_instance_shader_parameter(&"seconds", 0.0)
	if _mark.visible:
		_diameter = STAIN_DIAMETER_M * size
		_mark.texture_albedo = stain_for(_diameter)
		_mark.position = Vector3(0.0, -0.045, -0.27 * size)
		_mark.rotation.y = variation * TAU
		_mark.size = Vector3(0.4, 0.34, 0.4)
		_mark.modulate = Color.WHITE
	set_physics_process(true)


func _physics_process(delta: float) -> void:
	_time += delta
	if _time < FLIGHT_SEC:
		_drops.set_instance_shader_parameter(&"seconds", _time)
	elif _drops.visible:
		_drops.hide()
	if _mark.visible:
		if _time < 0.55:
			var width := _diameter * (0.15 + 0.85 * smoothstep(0.02, 0.47, _time))
			_mark.size = Vector3(width, 0.34, width)
		_mark.modulate.a = 1.0 - smoothstep(0.8, SOAK_SEC, _time)
	if _time >= _lifetime:
		set_physics_process(false)
		if _pool:
			_pool.release(self)
		else:
			queue_free()
