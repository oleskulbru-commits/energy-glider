class_name HoverDust
extends Node3D

## Short sand spray and lingering dust wake share the same ground contact.

const GliderPhysicsScript = preload("res://scripts/player/glider_physics.gd")
const SandParticleVfxScript = preload("res://scripts/vfx/sand_particle_vfx.gd")
const SandWave := preload("res://scripts/vfx/sand_wave.gd")
const LandingSandWave := preload("res://scripts/player/landing_sand_wave.gd")
const VfxIntensity := preload("res://scripts/vfx/vfx_intensity.gd")

const GROUND_OFFSET := 0.05
const RAY_LENGTH := 24.0
const WAKE_FADE_HEIGHT := 1.5
const WAKE_MAX_CLEARANCE := 2.75
const JUMP_RADIUS := 2.35
const JUMP_WAVE_SEC := 0.50
const LAUNCH_WAVE_START := 0.035
const JUMP_CARRY := 0.65
const MAX_JUMP_DRIFT := 5.5
const BOOST_RADIUS := 2.4
const BOOST_WAVE_SEC := 0.36
const BOOST_NOZZLE_OFFSET := 1.25

var surface_density := 1.0

@onready var _particles: GPUParticles3D = $Stream
@onready var _wake: GPUParticles3D = $Wake
@onready var _landing_wave := get_node_or_null("../LandingSandWave") as LandingSandWave
@onready var _jump_wave := SandWave.new()
@onready var _boost_wave := SandWave.new()

var _process_material: ParticleProcessMaterial
var _footprint: Vector3
var _velocity_min_base := 0.6
var _velocity_max_base := 1.8
var _scale_max_base := 0.44
var _alpha_base := 0.32
var _boosting := false
var _boost_pending := false
var _boost_age := 0.0
var _jump_pending := false
var _jump_age := 0.0
var _jump_origin := Vector3.ZERO
var _jump_drift := Vector3.ZERO


func _ready() -> void:
	top_level = true
	if _particles == null:
		push_error("HoverDust requires a GPUParticles3D child named Stream.")
		return
	SandParticleVfxScript.configure_gpu_hover_dust(_particles)
	SandParticleVfxScript.configure_glider_wake(_wake)
	# Brine mist uses the same particle preset but keeps its small puff mask.
	_wake.set_instance_shader_parameter(&"expanding_wake", true)
	_cache_bases()
	_particles.emitting = false
	_jump_wave.name = "JumpSandWave"
	_jump_wave.top_level = true
	_jump_wave.visible = false
	_jump_wave.profile = SandParticleVfxScript.glider_jump
	add_child(_jump_wave)
	_boost_wave.name = "BoostSandWave"
	_boost_wave.top_level = true
	_boost_wave.visible = false
	_boost_wave.profile = SandParticleVfxScript.boost.with_density(2.6)
	# The first half of the wave forms a fan behind the nozzle.
	_boost_wave.multimesh.visible_instance_count = SandWave.SPOKES >> 1
	add_child(_boost_wave)
	var player := get_parent() as GliderPlayer
	if player:
		player.jumped.connect(_on_jumped)
		player.boost_engaged.connect(_on_boost_engaged)


func _on_jumped() -> void:
	# The board processes first. Reuse this tick's spray contact below.
	_jump_pending = true


func _on_boost_engaged() -> void:
	_boost_pending = true


func _play_launch(player: GliderPlayer, point: Vector3, normal: Vector3, jump: bool) -> void:
	if player.has_method("over_walkway") and player.over_walkway():
		return
	# A buffered jump can fire in the same tick as a heavy landing.
	if _landing_wave and _landing_wave.overlaps_launch(point):
		return
	var gap := player.global_position.y - point.y - GliderPlayer.BOARD_BOTTOM_OFFSET
	if not point.is_finite() or not normal.is_finite() or normal.y < 0.5:
		return
	if gap < 0.0 or gap > GliderPhysicsScript.JUMP_MAX_CLEARANCE:
		return
	var wave := _jump_wave if jump else _boost_wave
	var strength := surface_density
	if GameSettings.preferences.get("reduced", false):
		strength *= 0.5
	var salt: Variant = _particles.get_instance_shader_parameter(&"salt_fraction")
	if salt != null:
		wave.set_instance_shader_parameter(&"salt_fraction", salt)
	if not jump:
		# Leave the fan on the launch plane. Its spokes run from left to
		# right through the rear half-circle, even on a banked dune.
		var yaw := player.get_yaw()
		var origin := point - MathUtil.yaw_forward(yaw).slide(normal).normalized() * BOOST_NOZZLE_OFFSET
		var phase := PI - yaw + PI / SandWave.SPOKES
		strength *= 0.65 * (1.0 - smoothstep(GliderPhysicsScript.BASE_HEIGHT, GliderPhysicsScript.HOVER_ZONE, gap))
		if strength <= 0.05:
			return
		_boost_age = 0.0
		wave.play(origin, player.get_terrain_manager(), BOOST_RADIUS, phase, strength, true, normal)
		wave.set_age(LAUNCH_WAVE_START)
		return

	strength *= VfxIntensity.GLIDER_JUMP_DUST
	# Carry some launch momentum along the contact plane. With uniform
	# deceleration the average speed is half the initial speed.
	_jump_age = 0.0
	_jump_origin = point
	var velocity := player.velocity.slide(normal) * JUMP_CARRY
	_jump_drift = (velocity * (0.5 * JUMP_WAVE_SEC)).limit_length(MAX_JUMP_DRIFT)
	_jump_wave.play(point, player.get_terrain_manager(), JUMP_RADIUS, player.get_yaw(), strength, true, normal)
	_jump_wave.set_age(LAUNCH_WAVE_START)


func _cache_bases() -> void:
	_process_material = _particles.process_material as ParticleProcessMaterial
	if _process_material == null:
		return
	_footprint = _process_material.emission_box_extents
	_velocity_min_base = _process_material.initial_velocity_min
	_velocity_max_base = _process_material.initial_velocity_max
	_scale_max_base = _process_material.scale_max
	_alpha_base = _process_material.color.a


func _sample_surface_contact(player: GliderPlayer) -> Dictionary:
	var terrain: TerrainManager = null
	if player.terrain_manager_path != NodePath():
		terrain = player.get_node_or_null(player.terrain_manager_path) as TerrainManager

	var world := get_world_3d()
	var space := world.direct_space_state if world != null else null
	return TerrainQuery.sample_surface(
		terrain,
		space,
		player.global_position.x,
		player.global_position.z,
		player.global_position.y,
		1.5,
		[player.get_rid()],
		2.0,
		RAY_LENGTH
	)


func _stop_emission() -> void:
	_particles.emitting = false
	_wake.emitting = false


func _physics_process(delta: float) -> void:
	if _particles == null or _process_material == null:
		return
	var player := get_parent() as GliderPlayer
	if player == null:
		return

	var jump := _jump_pending and player.is_piloted()
	var kick := _boost_pending and player.is_piloted()
	_jump_pending = false
	_boost_pending = false
	if _boost_wave.visible:
		_boost_age += delta
		if player.is_run_ended() or not player.is_piloted():
			_boost_wave.hide()
		else:
			_boost_wave.set_age(lerpf(LAUNCH_WAVE_START, SandWave.LAUNCH_SEC, _boost_age / BOOST_WAVE_SEC))
	if _jump_wave.visible:
		_jump_age += delta
		if player.is_run_ended() or not player.is_piloted():
			_jump_wave.hide()
		else:
			var t := minf(_jump_age / JUMP_WAVE_SEC, 1.0)
			_jump_wave.global_position = _jump_origin + _jump_drift * (t * (2.0 - t))
			_jump_wave.set_age(lerpf(LAUNCH_WAVE_START, SandWave.LAUNCH_SEC, t))

	var terrain := player.get_terrain_manager()
	if player.is_run_ended() or (terrain != null and terrain.on_home_deck(player.global_position)):
		_stop_emission()
		return

	var clearance := player.get_clearance()
	var in_hover_band := clearance <= GliderPhysicsScript.HOVER_ZONE
	var low_glide := player.is_gliding() and clearance < GliderPhysicsScript.GLIDE_EXIT_HEIGHT
	var spray := in_hover_band and (player.is_grounded() or low_glide)
	# Fine dust can still lift below a low pass after the coarse spray stops.
	var horizontal_speed := MathUtil.horizontal_speed(player.velocity)
	var wake_ratio := smoothstep(4.0, GliderPhysicsScript.FLAT_MAX_SPEED, horizontal_speed)
	wake_ratio *= 1.0 - smoothstep(WAKE_FADE_HEIGHT, WAKE_MAX_CLEARANCE, clearance)
	var leave_wake := wake_ratio > 0.01 and (spray or player.is_gliding())
	if not spray and not leave_wake and not jump:
		_stop_emission()
		return

	var surface := _sample_surface_contact(player)
	if surface.is_empty():
		_stop_emission()
		return

	var surface_normal: Vector3 = surface.normal
	if terrain and (jump or (kick and spray)):
		_play_launch(player, surface.position, surface_normal, jump)
	global_position = surface.position + surface_normal * GROUND_OFFSET
	# Keep the wide axis across the board, even when carving across a slope.
	var side := surface_normal.cross(MathUtil.yaw_forward(player.get_yaw())).normalized()
	if side.is_zero_approx():
		global_basis = TerrainQuery.basis_from_up(surface_normal)
	else:
		global_basis = Basis(side, surface_normal, side.cross(surface_normal))

	if leave_wake:
		_wake.amount_ratio = wake_ratio
	_wake.emitting = leave_wake
	if not spray:
		_particles.emitting = false
		return

	var height_strength := 1.0 - smoothstep(
		GliderPhysicsScript.GLIDE_ENTER_HEIGHT,
		GliderPhysicsScript.HOVER_ZONE,
		clearance
	)
	var compression := clampf(
		(GliderPhysicsScript.BASE_HEIGHT - clearance) / 0.15,
		0.0,
		1.0
	)
	var speed_strength := clampf(horizontal_speed / 8.0, 0.35, 1.0)
	var intensity := clampf(height_strength * lerpf(0.55, 1.0, compression) * speed_strength, 0.0, 1.0)

	if intensity < 0.05:
		_particles.emitting = false
		return

	# At speed the board has already left the ring by peak compression.
	# Throw sand from the current contact while the hover recovers.
	var pressure := 0.0
	if _landing_wave and _landing_wave.visible and player.is_grounded():
		if not player.has_method("over_walkway") or not player.over_walkway():
			pressure = _landing_wave.recovery_pressure() * height_strength
	_apply_spray(horizontal_speed, intensity, player.is_boost_active(), pressure)


func _apply_spray(speed: float, intensity: float, boosting: bool, pressure: float) -> void:
	if _boosting != boosting:
		_boosting = boosting
		_particles.amount_ratio = 1.0 if boosting else SandParticleVfxScript.HOVER_CRUISE_RATIO
		var profile := SandParticleVfxScript.boost if boosting else SandParticleVfxScript.hover
		profile.apply_to(_particles)
	var ride := smoothstep(0.0, GliderPhysicsScript.FLAT_MAX_SPEED, speed)
	var kick := 1.0 + 1.8 * ride + (2.2 if boosting else 0.0) + 2.6 * pressure
	var width := _footprint.x + 0.20 * ride + (0.30 if boosting else 0.0) + 1.1 * pressure
	_particles.emitting = true
	_process_material.scale_max = _scale_max_base * (1.0 + 1.15 * pressure)
	_process_material.emission_box_extents = Vector3(width, _footprint.y, _footprint.z)
	_process_material.initial_velocity_min = _velocity_min_base * lerpf(0.7, 1.15, intensity) * kick
	_process_material.initial_velocity_max = _velocity_max_base * lerpf(0.75, 1.25, intensity) * kick
	# At low speed the same puffs overlap in a small patch under the board.
	# Fade that overlap without changing the kick or spread.
	var speed_density := lerpf(SandParticleVfxScript.IDLE_SPRAY_RATIO, 1.0, ride)
	var alpha := _alpha_base * (intensity * speed_density + 0.72 * pressure) * surface_density
	var base_color := _process_material.color
	_process_material.color = Color(base_color.r, base_color.g, base_color.b, alpha)
