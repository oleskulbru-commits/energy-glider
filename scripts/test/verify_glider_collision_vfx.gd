extends SceneTree

## godot --headless --fixed-fps 60 --script res://scripts/test/verify_glider_collision_vfx.gd
const RigScene := preload("res://scenes/player/player_rig.tscn")
const Effects := preload("res://scripts/player/player_effects.gd")
const Contact := preload("res://scripts/vfx/glider_collision_vfx.gd")
const Surface := Contact.Surface
const RunRandom := preload("res://scripts/game/run_random.gd")

class Ground extends TerrainManager:
	var region := "Fractures"
	var slope := 0.0

	func _ready() -> void:
		set_process(false)

	func sample_height(_x: float, z: float) -> float:
		return z * slope

	func sample_normal(_x: float, _z: float, _epsilon := 1.0) -> Vector3:
		return Vector3(0, 1, -slope).normalized()

	func biome_location(_point: Vector3) -> PackedStringArray:
		return PackedStringArray([region])

var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		_failed = true


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var ground := Ground.new()
	ground.name = "Ground"
	world.add_child(ground)
	var rig := RigScene.instantiate() as PlayerRig
	for child in rig.get_children():
		if child.name not in [&"Glider", &"PlayerHealth", &"PlayerEffects", &"GliderHUD", &"EnemyAudio"]:
			child.free()
	rig.get_node("Glider/HoverboardAudio").free()
	var board := rig.get_node("Glider") as GliderPlayer
	board.terrain_manager_path = ^"../../Ground"
	board.collision_mask = 17 # Same terrain + tower layers as the campaign.
	world.add_child(rig)
	rig.get_node("GliderHUD").set_process(false)
	var effects := rig.get_node("PlayerEffects") as Effects
	var fx := effects._contacts
	var wall := StaticBody3D.new()
	wall.name = "TerrainCollision"
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1, 6, 60)
	wall.add_child(shape)
	wall.position = Vector3(-0.5, 1, 0)
	ground.add_child(wall)
	await physics_frame

	var regions := ["Fractures", "Salt Flats", "Dunes"]
	for index in regions.size():
		fx.clear()
		var region: String = regions[index]
		ground.region = region
		var z := (index - 1) * 15.0
		board.teleport_to(Vector3(3.0, 0.75, z), PlayerRig.SPAWN_YAW_WEST)
		board.linear_velocity = Vector3.LEFT * 31.0
		for tick in 22:
			await physics_frame
			if tick == 9:
				_check(fx.dust.emitting and fx.dust.direction.x > 0.5, region + " missing wall spray")
				_check(fx.dust.global_position.y > board.global_position.y + 0.1, "Spray below the visible rail")
				_check(fx.chips.emitting == (region != "Dunes"), region + " incorrect fragments")
				_check(fx.sparks.emitting == (region == "Fractures"), region + " incorrect sparks")
				_check(fx.dust.get_instance_shader_parameter(&"salt_fraction") == (1.0 if region == "Salt Flats" else 0.0),
						region + " wrong mineral palette")
	wall.free()
	fx.clear()
	ground.slope = 0.48
	board.teleport_to(Vector3(25, 0.75, 0), PlayerRig.SPAWN_YAW_WEST)
	board.linear_velocity = Vector3.LEFT * 26.0
	for tick in 5:
		await physics_frame
	_check(fx.powder.emitting and not fx.grind.emitting and not fx.flash.visible, "Bank carve should lift powder alone")
	ground.slope = 0.0
	board.teleport_to(Vector3(25, 0.75, 0), PlayerRig.SPAWN_YAW_WEST)
	for tick in 6:
		await physics_frame
	_check(not fx.powder.emitting, "Carve trail survived separation")
	board.freeze = true
	_verify_layers(fx)
	board.end_run("verify")
	_check(not fx.chips.emitting and not fx.flash.visible and not fx.is_physics_processing(), "Contact survived run end")
	current_scene = null
	world.free()
	if not _failed:
		print("Glider collision VFX verification passed.")
	quit(int(_failed))


func _verify_layers(fx: Contact) -> void:
	var count := fx.get_child_count()
	var combat := RunRandom.combat.state
	var loot := RunRandom.loot.state
	var p := Vector3.UP * 0.7
	fx.clear()
	fx.scrape(p, Vector3.RIGHT, Vector3.BACK * 6, Surface.SANDSTONE, false)
	_check(fx.powder.emitting and not fx.grind.emitting, "Light brush should stay soft")
	fx.scrape(p, Vector3.RIGHT, Vector3.BACK * 32, Surface.SANDSTONE, false)
	_check(fx.grind.emitting and fx.grind.direction.z < -0.5, "Fast grind should trail behind the board")
	for tick in 8:
		fx._physics_process(1.0 / 60.0)
		fx.scrape(p, Vector3.RIGHT, Vector3.BACK * 32, Surface.SANDSTONE, false)
	_check(not fx.grind.emitting and fx.powder.emitting, "Sparks should skip while powder continues")
	fx.impact(p, Vector3.RIGHT, 16, Vector3.BACK * 30, Surface.SANDSTONE, 0, false)
	_check(fx.sparks.direction.z < -0.5 and fx.chips.direction.x > 0.5, "Glancing burst lost the slide")
	_check(fx.dust.color_ramp.sample(0.05).a == 0 and fx.dust.color_ramp.sample(0.3).a > 0.5, "Missing delayed dust")
	fx._physics_process(0.07)
	_check(not fx.flash.visible and not fx.grind.emitting, "Flash or grind lasted too long")
	fx.clear()
	fx.impact(p, Vector3.RIGHT, 42, Vector3.ZERO, Surface.STEEL, 0, false)
	var cruising := fx.sparks.amount
	fx.impact(p, Vector3.RIGHT, 95, Vector3.ZERO, Surface.STEEL, 0, false)
	var full := fx.sparks.amount
	_check(fx.flash.visible and not fx.dust.emitting and full > cruising and full <= 32, "Steel response saturated early")
	_check(fx.chips.multimesh.mesh is ArrayMesh and fx.chips.multimesh.instance_count <= 16, "Shard batch budget")
	var chip := fx.chips._pool[0]
	chip.position.y = fx.chips._floor_y + 0.002
	chip.velocity.y = -4.0
	fx.chips._process(0.016)
	_check(chip.bounced and chip.velocity.y > 0.0 and chip.velocity.y < 2.0, "Missing damped bounce")
	fx.chips._process(0.15)
	_check(chip.velocity.is_zero_approx(), "Shard bounced twice")
	fx.chips._process(0.36)
	_check(not fx.chips.is_processing() and fx.chips.multimesh.visible_instance_count == 0, "Shard batch stayed active")
	fx.impact(p, Vector3.RIGHT, 95, Vector3.ZERO, Surface.STEEL, 0, true)
	_check(fx.sparks.amount < full and fx._flash_gain < 0.5, "Reduced effects should soften sparks and flash")
	_check(fx.get_child_count() == count, "Contact spawned extra emitters")
	_check(RunRandom.combat.state == combat and RunRandom.loot.state == loot, "VFX consumed gameplay randomness")
