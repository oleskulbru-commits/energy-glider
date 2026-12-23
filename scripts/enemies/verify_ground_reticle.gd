extends SceneTree

const MissileScene := preload("res://scenes/enemies/rebel_drones/missile_drone.tscn")
const ReticleMaterial := preload("res://assets/materials/vfx/ground_reticle_material.tres")
var _failed := false


class Dune extends TerrainManager:
	func _ready() -> void:
		pass

	func sample_height(x: float, z: float) -> float:
		return 0.25 * x + 0.1 * z * z


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var terrain := Dune.new()
	world.add_child(terrain)
	terrain.set_process(false)
	var player := Node3D.new()
	world.add_child(player)
	var drone := MissileScene.instantiate() as MissileDrone
	world.add_child(drone)
	drone.configure(terrain, player)
	drone.set_physics_process(false)
	drone.position = Vector3(-20, 8, 6)
	drone.rotation = Vector3(0.1, 0.6, -0.15)
	drone._begin_hail(2)
	drone._fire_next_rocket()
	drone._fire_next_rocket()
	var directions := PackedVector3Array()
	for child in world.get_children():
		if child is DroneRocket:
			directions.append(child._launch_dir)
			_verify_warning(child, terrain)
	_check(directions.size() == 2, "Two ground launches should produce two independent warnings")
	if directions.size() == 2:
		_check(directions[0].angle_to(directions[1]) > deg_to_rad(15.0),
				"Consecutive ground launches should leave the drone on separate paths")
	_verify_overlapping_volleys(drone, terrain, player)
	_verify_surface_fallback(terrain)
	if not _failed:
		print("Ground reticle verification passed.")
	quit(1 if _failed else 0)


func _verify_warning(rocket: DroneRocket, terrain: TerrainManager) -> void:
	var reticle := rocket.get_child(-1) as GroundReticle
	_check(reticle != null, "A ground missile should own its warning")
	if not reticle:
		return
	var duration := DroneRocket.STRAIGHT_SEC + rocket._flight_sec
	_check(is_equal_approx(reticle._life, duration), "Warning must follow the random flight duration")
	_check(is_equal_approx(rocket.get_node("ProjectileVisual").scale.x, DroneRocket.MISSILE_SCALE)
			and DroneRocket.MISSILE_SCALE < CombatDrone.DRONE_SIZE_MULT,
			"Volley missiles should not inherit the drone hull scale")
	var anchor := reticle.global_transform
	_check(anchor.basis.is_equal_approx(Basis.IDENTITY), "Launcher rotation must not tilt the footprint")
	var spot := reticle.get_node_or_null("ReticleProjector") as SpotLight3D
	var initial_pattern: Texture2D
	if RenderingServer.get_current_rendering_method() == &"forward_plus" and root.positional_shadow_atlas_size > 0:
		_check(spot != null, "Forward+ should project the warning onto the dune")
	if spot:
		_check(not reticle.has_node("ReticleQuad"), "A projected marker must not also draw a flat ring")
		_check(spot.light_cull_mask == TerrainManager.GROUND_LIGHT_MASK and spot.shadow_caster_mask == 0,
				"Only sand should receive the projection, without additional shadow casters")
		_check(spot.shadow_enabled and spot.light_projector != null, "Missing projector texture or shadow matrix")
		_check(spot.global_basis.z.is_equal_approx(Vector3.UP), "Projection should shine straight down")
		var height := spot.global_position.y - terrain.sample_height(anchor.origin.x, anchor.origin.z)
		var radius := height * tan(deg_to_rad(spot.spot_angle)) * (2.0 * GroundReticle.RING_PX / GroundReticle.MASK_SIZE)
		_check(is_equal_approx(radius, GroundReticle.MARKER_RADIUS_M), "Projected ring changed size")
		_check(spot.light_color.b > spot.light_color.r, "Incoming warning should start blue")
		initial_pattern = spot.light_projector
	else:
		_check(reticle.has_node("ReticleQuad"), "Renderer must show a warning without a projector")
	rocket._physics_process(0.2)
	reticle._physics_process(0.2)
	_check(reticle.global_transform.is_equal_approx(anchor), "Warning should stay fixed during flight")
	reticle._physics_process(duration - 0.21)
	if spot:
		_check(spot.light_color.r > spot.light_color.b, "Warning should turn amber just before impact")
		_check(spot.light_projector != initial_pattern, "Projected notches did not close")
	_check(not reticle.is_queued_for_deletion(), "Warning disappeared before impact")
	reticle._physics_process(0.02)
	_check(reticle.is_queued_for_deletion(), "Warning should expire at impact")


func _verify_overlapping_volleys(drone: MissileDrone, terrain: TerrainManager, player: Node3D) -> void:
	# Two full sets of airborne missiles aimed at the same stationary player.
	var other := MissileScene.instantiate() as MissileDrone
	current_scene.add_child(other)
	other.configure(terrain, player)
	other.set_physics_process(false)
	other.position = Vector3(15, 8, -6)
	drone._rng_hail.seed = 215
	other._rng_hail.seed = 307
	drone._begin_hail(14)
	other._begin_hail(14)
	for i in 14:
		drone._fire_next_rocket()
		other._fire_next_rocket()
	var centers := PackedVector2Array()
	for warning: GroundReticle in get_nodes_in_group(GroundReticle.ACTIVE_GROUP):
		if warning.is_queued_for_deletion():
			continue
		var rocket := warning.get_parent() as DroneRocket
		var center := Vector2(warning.global_position.x, warning.global_position.z)
		_check(center.is_equal_approx(Vector2(rocket._impact.x, rocket._impact.z)),
				"Each warning must stay centered on its own impact")
		for previous in centers:
			_check(center.distance_to(previous) >= MissileDrone.LANDING_GAP_M - 0.001,
					"Simultaneous ground warnings need clearance across drones, even on slopes")
		centers.append(center)
		warning.queue_free()
	_check(centers.size() == 28, "Spacing must preserve every missile and warning")
	var offset := Vector3(1, 0, -2)
	_check(drone._clear_landing(Vector3.ZERO, offset) == offset, "Expired warnings must release their space")


func _verify_surface_fallback(terrain: TerrainManager) -> void:
	var viewport := SubViewport.new()
	viewport.positional_shadow_atlas_size = 0
	root.add_child(viewport)
	var reticle := GroundReticle.new()
	viewport.add_child(reticle)
	var duration := 1.5
	reticle.place(Vector3.ZERO, duration, terrain)
	_check(not reticle.has_node("ReticleProjector"), "Disabled shadow atlas needs a surface warning")
	var mesh := reticle.get_node("ReticleQuad") as MeshInstance3D
	_check(mesh.material_override == ReticleMaterial, "Volley markers should share one material")
	_check(GroundReticle.WARNING.is_equal_approx(ReticleMaterial.get_shader_parameter(&"warning_color")),
			"Fallback must use the projector's cyan warning color")
	_check(GroundReticle.IMMINENT.is_equal_approx(ReticleMaterial.get_shader_parameter(&"imminent_color")),
			"Fallback must use the projector's amber impact color")
	_check(is_equal_approx(GroundReticle.MARKER_RADIUS_M, 2.5)
			and mesh.mesh.get_aabb().size.x > 2.0 * GroundReticle.MARKER_RADIUS_M,
			"Five-metre marker needs room for its pixel outline")
	var vertices: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for v in vertices:
		var p := mesh.to_global(v)
		_check(is_equal_approx(p.y, terrain.sample_height(p.x, p.z) + GroundReticle.GROUND_LIFT_M),
				"Marker should follow the dune at every sample")
	reticle._physics_process(0.2)
	if DisplayServer.get_name() != "headless":
		_check(is_equal_approx(mesh.get_instance_shader_parameter(&"radius_m"), GroundReticle.MARKER_RADIUS_M),
				"Outer ring must keep its compact footprint")
		_check(is_equal_approx(mesh.get_instance_shader_parameter(&"seconds_left"), duration - 0.2),
				"Shader must receive the remaining time to impact")
	viewport.queue_free()


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
