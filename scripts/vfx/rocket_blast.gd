class_name RocketBlast
extends Node3D

## Shared blast effects. The main fireball, impact light, scorch,
## camera shake and sparks still belong to AerialExplosionVfx.
enum Kind { LAUNCH, IMPACT, DRONE_IMPACT, DRONE_DEATH }

const NOISE := preload("res://assets/materials/vfx/sand_noise.tres")
const FLASH := preload("res://shaders/rocket_flash.gdshader")
const SandWave := preload("res://scripts/vfx/sand_wave.gd")
const FRAGMENTS := preload("res://shaders/rocket_fragments.gdshader")
const SHARDS := 7
const TRAIL_STEPS := 15
const LIFT_CLEARANCE := 3.5
const LAUNCH_SEC := SandWave.LAUNCH_SEC
const DEBRIS_SEC := 1.65
const BLAST_SEC := 2.4
const BILLOWS := 14
const DRONE_IMPACT_SCALE := 2.52
const DRONE_DEATH_SCALE := 0.63
const DRONE_PLUMES := &"drone_impact_plumes"
const IMPACT_WAVES := &"rocket_impact_waves"
const SHARE_WAVE_SEC := 0.26
const PLAYER_RESERVE := 8

static var _flash_mesh: QuadMesh
static var _fragment_batch: MultiMesh
static var _smoke_batch: MultiMesh
static var _presets: Dictionary[AerialExplosionPreset, AerialExplosionPreset] = {}

var _pool: DebrisBudget.EffectPool
var _flash := MeshInstance3D.new()
var _sand := SandWave.new()
var _debris := MultiMeshInstance3D.new()
var _smoke := MultiMeshInstance3D.new()
var _wind: WindField
var _drift := Vector2.ZERO
var _age := 0.0
var _launch := false
var _wave_radius := 0.0


static func explosion_preset(
	source: AerialExplosionPreset = AerialExplosionVfx.DefaultPresetResource
) -> AerialExplosionPreset:
	if _presets.has(source):
		return _presets[source]
	# Preserve each weapon's shake, sparks and scorch. Leave the full
	# flipbook untouched for explosions that have no dynamic plume.
	var preset := source.duplicate() as AerialExplosionPreset
	preset.material = source.material.duplicate() as ShaderMaterial
	preset.material.set_shader_parameter(&"camera_fade_distance", 6.5)
	preset.material.set_shader_parameter(&"fire_only", true)
	# Frame 16 is the first fully cold frame of aerial_explode_2.
	preset.frame_count = 16
	# Only this short sequence stays within the central 60% of the quad.
	if source == AerialExplosionVfx.DefaultPresetResource or source == AerialExplosionVfx.DronePresetResource:
		preset.material.set_shader_parameter(&"visible_span", 0.60)
	preset.fps = 31.0
	preset.smoke_mix = 0.0
	preset.light_color = Color(1.0, 0.47, 0.18)
	preset.light_energy = 24.0
	preset.light_range_m = 17.0
	if source == AerialExplosionVfx.DronePresetResource:
		# Keep the enlarged drone fireball clear of the riding camera.
		preset.material.set_shader_parameter(&"camera_fade_distance", 12.0)
		# The particle scale and its quad both grow with the blast radius.
		# Cancel the second doubling for this volley.
		preset.spark_length_mult = 0.5
		# The large fireballs share a few nearby lights during a hail.
		# Keep the range local even when the sprite grows to 25 metres.
		preset.light_energy = 26.0
		preset.light_range_m = 20.0
	preset.spawn_ground_sand = false
	_presets[source] = preset
	return preset


static func spawn(parent: Node, point: Vector3, kind: Kind, critical := false) -> void:
	var tree := parent.get_tree()
	var drone_impact := kind == Kind.DRONE_IMPACT
	var breakup := kind == Kind.DRONE_DEATH
	# A hail can land 40 missiles in one small area. Each hit gets its own
	# fireball, but close neighbours can share the same expanding plume.
	if drone_impact:
		for other: RocketBlast in tree.get_nodes_in_group(DRONE_PLUMES):
			if other._age < 0.45 and other.global_position.distance_squared_to(point) < 16.0:
				return
	var budget := DebrisBudget.find_in_tree(tree)
	var effect: RocketBlast
	if budget:
		var reserve := PLAYER_RESERVE if drone_impact or breakup else 0
		effect = budget.rocket_blasts.acquire(parent, RocketBlast.new, reserve) as RocketBlast
		if not effect:
			return
		effect._pool = budget.rocket_blasts
	else:
		effect = RocketBlast.new()
		parent.add_child(effect)
	# The same pool also serves player hits and launches. Reset on every use.
	if breakup:
		# The hull supplies real tumbling fragments and their landing effects.
		effect.scale = Vector3.ONE * DRONE_DEATH_SCALE
	elif drone_impact:
		effect.scale = Vector3.ONE * DRONE_IMPACT_SCALE
		effect.add_to_group(DRONE_PLUMES)
	else:
		effect.scale = Vector3.ONE
	var terrain := tree.get_first_node_in_group(&"terrain_manager") as TerrainManager
	effect._play(point, null if breakup else terrain, kind, critical)


static func _quad(shader: Shader, priority: int) -> QuadMesh:
	var material := ShaderMaterial.new()
	material.shader = shader
	material.render_priority = priority
	material.set_shader_parameter(&"sand_noise", NOISE)
	var quad := QuadMesh.new()
	quad.material = material
	return quad


static func _batch(quad: QuadMesh, count: int, extent: float) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = quad
	batch.instance_count = count
	batch.custom_aabb = AABB(-Vector3.ONE * extent, Vector3.ONE * extent * 2.0)
	for i in count:
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	return batch


static func _make_fragments() -> MultiMesh:
	# One hot tip and a row of delayed smoke samples travel along each arc.
	var batch := _batch(_quad(FRAGMENTS, 2), SHARDS * TRAIL_STEPS, 16.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 811
	for i in SHARDS:
		var angle := (i + rng.randf_range(-0.32, 0.32)) * TAU / SHARDS
		var v := Vector3(sin(angle), 0, cos(angle)) * rng.randf_range(4.0, 11.0)
		v.y = rng.randf_range(5.5, 14.0)
		for j in TRAIL_STEPS:
			var lag := float(j) / (TRAIL_STEPS - 1)
			batch.set_instance_custom_data(i * TRAIL_STEPS + j, Color(v.x, v.y, v.z, lag))
	return batch


func _ready() -> void:
	if not _flash_mesh:
		_flash_mesh = _quad(FLASH, 3)
		_fragment_batch = _make_fragments()
		_smoke_batch = _batch(RocketTrail.smoke_quad(BLAST_SEC, true), BILLOWS, 16.0)
	top_level = true
	_flash.mesh = _flash_mesh
	_flash.extra_cull_margin = 5.0
	_debris.multimesh = _fragment_batch
	_smoke.multimesh = _smoke_batch
	for part in [_flash, _sand, _debris, _smoke]:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(part)


func _play(point: Vector3, terrain: TerrainManager, kind: Kind, critical: bool) -> void:
	global_position = point
	_age = 0.0
	_launch = kind == Kind.LAUNCH
	var phase := float((get_instance_id() + Engine.get_physics_frames() * 19) % 991) * 0.13
	_flash.show()
	_flash.set_instance_shader_parameter(&"launch", _launch)
	_flash.set_instance_shader_parameter(&"critical", critical)
	_flash.set_instance_shader_parameter(&"phase", phase)
	_debris.visible = not _launch and kind != Kind.DRONE_DEATH
	_smoke.visible = not _launch
	if not _launch:
		_debris.rotation.y = phase
		_wind = get_tree().get_first_node_in_group(&"wind_field") as WindField
		_debris.set_instance_shader_parameter(&"wind", _wind.get_wind_at(point) if _wind else Vector3.ZERO)
		_drift = Vector2.ZERO
		_smoke.set_instance_shader_parameter(&"seed_phase", phase)
	_place_wave(point, terrain, phase)
	_update_parts()
	set_physics_process(true)


func _place_wave(point: Vector3, terrain: TerrainManager, phase: float) -> void:
	_sand.hide()
	if not terrain:
		return
	var y := terrain.sample_height(point.x, point.z)
	var clearance := point.y - y
	if clearance > LIFT_CLEARANCE or clearance < -0.5:
		return
	var strength := 1.0 - smoothstep(1.2, LIFT_CLEARANCE, clearance)
	var radius := (2.3 if _launch else SandWave.IMPACT_RADIUS) * scale.x * lerpf(0.62, 1.0, strength)
	var ground := Vector3(point.x, y, point.z)
	if not _launch:
		# Share just the ground ring before sampling its 32 spokes. Each
		# impact still gets its own flash, fragments and rising smoke.
		if _shares_wave(ground, radius):
			return
		_wave_radius = radius
		add_to_group(IMPACT_WAVES)
	_sand.set_instance_shader_parameter(&"impact", not _launch)
	_sand.play(ground, terrain, radius, phase, strength, _launch)


func _shares_wave(ground: Vector3, radius: float) -> bool:
	for other: RocketBlast in get_tree().get_nodes_in_group(IMPACT_WAVES):
		# Keep player and drone hits distinct. A weak airburst or a wave
		# below a ledge should never swallow a full ground strike.
		if other._age >= SHARE_WAVE_SEC or not is_equal_approx(other.scale.x, scale.x):
			continue
		if other._wave_radius < radius * 0.9 or other.get_world_3d() != get_world_3d():
			continue
		var delta := other._sand.global_position - ground
		var reach := minf(radius, other._wave_radius) * 0.55
		if absf(delta.y) < reach * 0.4 and delta.length_squared() < reach * reach:
			return true
	return false


func _update_parts() -> void:
	if _flash.visible:
		_flash.set_instance_shader_parameter(&"seconds", _age)
		_flash.visible = _age < (0.12 if _launch else 0.38)
	if _sand.visible:
		_sand.set_age(_age)
		if not _sand.visible and not _launch:
			remove_from_group(IMPACT_WAVES)
	if _debris.visible:
		_debris.set_instance_shader_parameter(&"seconds", _age)
		_debris.visible = _age < DEBRIS_SEC
	if _smoke.visible:
		_smoke.set_instance_shader_parameter(&"seconds", _age)
		_smoke.set_instance_shader_parameter(&"wind_path", _drift)


func _physics_process(delta: float) -> void:
	_age += delta
	if _smoke.visible and is_instance_valid(_wind):
		var wind := _wind.get_wind_at(global_position)
		_drift += Vector2(wind.x, wind.z) * delta
	_update_parts()
	if _age >= (LAUNCH_SEC if _launch else BLAST_SEC):
		set_physics_process(false)
		if is_in_group(DRONE_PLUMES):
			remove_from_group(DRONE_PLUMES)
		if _pool:
			_pool.release(self)
		else:
			queue_free()
