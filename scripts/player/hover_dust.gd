class_name HoverDust
extends Node3D

## Short sand spray and lingering dust wake share the same ground contact.

const GliderPhysicsScript = preload("res://scripts/player/glider_physics.gd")
const SandParticleVfxScript = preload("res://scripts/vfx/sand_particle_vfx.gd")

const GROUND_OFFSET := 0.05
const RAY_LENGTH := 24.0
const WAKE_FADE_HEIGHT := 1.5
const WAKE_MAX_CLEARANCE := 2.75

var surface_density := 1.0

@onready var _particles: GPUParticles3D = $Stream
@onready var _wake: GPUParticles3D = $Wake

var _process_material: ParticleProcessMaterial
var _footprint: Vector3
var _velocity_min_base := 0.6
var _velocity_max_base := 1.8
var _alpha_base := 0.32
var _boosting := false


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


func _cache_bases() -> void:
	_process_material = _particles.process_material as ParticleProcessMaterial
	if _process_material == null:
		return
	_footprint = _process_material.emission_box_extents
	_velocity_min_base = _process_material.initial_velocity_min
	_velocity_max_base = _process_material.initial_velocity_max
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


func _physics_process(_delta: float) -> void:
	if _particles == null or _process_material == null:
		return
	var player := get_parent() as GliderPlayer
	if player == null:
		return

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
	if not spray and not leave_wake:
		_stop_emission()
		return

	var surface := _sample_surface_contact(player)
	if surface.is_empty():
		_stop_emission()
		return

	var surface_normal: Vector3 = surface.normal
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

	_apply_spray(horizontal_speed, intensity, player.is_boost_active())


func _apply_spray(speed: float, intensity: float, boosting: bool) -> void:
	if _boosting != boosting:
		_boosting = boosting
		_particles.amount_ratio = 1.0 if boosting else SandParticleVfxScript.HOVER_CRUISE_RATIO
		var profile := SandParticleVfxScript.boost if boosting else SandParticleVfxScript.hover
		profile.apply_to(_particles)
	var ride := smoothstep(0.0, GliderPhysicsScript.FLAT_MAX_SPEED, speed)
	var kick := 1.0 + 1.8 * ride + (2.2 if boosting else 0.0)
	var width := _footprint.x + 0.20 * ride + (0.30 if boosting else 0.0)
	_particles.emitting = true
	_process_material.emission_box_extents = Vector3(width, _footprint.y, _footprint.z)
	_process_material.initial_velocity_min = _velocity_min_base * lerpf(0.7, 1.15, intensity) * kick
	_process_material.initial_velocity_max = _velocity_max_base * lerpf(0.75, 1.25, intensity) * kick
	# At low speed the same puffs overlap in a small patch under the board.
	# Fade that overlap without changing the kick or spread.
	var speed_density := lerpf(SandParticleVfxScript.IDLE_SPRAY_RATIO, 1.0, ride)
	var alpha := _alpha_base * intensity * surface_density * speed_density
	var base_color := _process_material.color
	_process_material.color = Color(base_color.r, base_color.g, base_color.b, alpha)
