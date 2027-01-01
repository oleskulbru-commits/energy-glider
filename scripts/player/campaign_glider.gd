extends "res://scripts/test/salt_flats_glider.gd"

## Keep the same rigid body, upgrades, health and momentum for the full run.
## Only the local terrain support changes when a column boundary is crossed.
const Campaign := preload("res://scripts/terrain/campaign_terrain.gd")
const Descent := preload("res://scripts/test/fractured_fall.gd")

var _region: Campaign.Ground
var _descent: Descent


func _ready() -> void:
	_ramps.clear()
	super._ready()
	var terrain := _terrain_manager as Campaign
	if terrain:
		for region in terrain.regions:
			if region is Wasteland:
				# Prepare both fall shaders during loading, before the first crossing.
				_prepare_descent.call_deferred()
				break


func _prepare_descent() -> void:
	if _descent or not is_inside_tree():
		return
	_descent = Descent.new()
	get_parent().add_child(_descent)
	_descent.setup(self)


func teleport_to(world_pos: Vector3, yaw: float) -> void:
	super.teleport_to(world_pos, yaw)
	var terrain := _terrain_manager as Campaign
	if terrain and terrain.region_at_x(world_pos.x) != _region:
		_enter_region(terrain.region_at_x(world_pos.x))


func _physics_process(delta: float) -> void:
	var terrain := _terrain_manager as Campaign
	if terrain:
		var next := terrain.region_at_x(global_position.x)
		if next != _region:
			_enter_region(next)
	super._physics_process(delta)
	if _descent:
		if fall_depth > 0.0:
			_descent.track(self, (get_parent() as PlayerRig).get_follow_camera(), delta)
		elif _descent.active:
			_descent.reset()


func _enter_region(next: Campaign.Ground) -> void:
	_region = next
	canyon_plan = next.plan if next is Campaign.Canyons else null
	canyon_origin_x = next.global_position.x if next else 0.0
	_on_bridge = false
	set_collision_mask_value(1, next != null)
	_clear_plate_support()
	_support = null
	_ramps.clear()
	if next is Campaign.Salt:
		for ramp: Ruins.Ramp in next.plan.ramps:
			var site := ramp.site + Vector2(next.position.x, 0.0)
			_ramps.append(Ruins.Ramp.new(site, ramp.lip, ramp.uphill, ramp.run, ramp.width, ramp.deck))
	if next is Wasteland:
		tilted_plates = true
		_prepare_descent()


func _fracture_field() -> Wasteland:
	return _region as Wasteland


func _uses_cliffs() -> bool:
	return _region != null and not _region is Wasteland
