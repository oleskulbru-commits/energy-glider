extends Node

## Editor play only. Ordinary crossings never pause, reset combat or move the rider.
const Terrain := preload("res://scripts/terrain/campaign_terrain.gd")
const APPROACH_M := 192.0
@onready var ground: Terrain = $"../TerrainManager"
@onready var rig: PlayerRig = $"../PlayerRig"
@onready var director: EonDirector = $"../EonDirector"
@onready var bosses: BossDirector = $"../BossDirector"
@onready var stream: EnemyStreamSpawner = $"../EnemyStreamSpawner"
var loading := false


func _ready() -> void:
	set_process_input(OS.has_feature("editor"))
	if OS.has_feature("editor") and ground.plan:
		var route := PackedStringArray()
		for visit in ground.plan.stretches:
			var label := str(Terrain.Biome.keys()[visit.biome]).capitalize()
			route.append("%d–%d %s" % [visit.legs[0].tower, visit.legs[-1].tower, label])
		print("Campaign seed %d   %s" % [ground.world_seed, "  →  ".join(route)])


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.ctrl_pressed:
		var index: int = event.keycode - KEY_1
		if index >= 0 and index < mini(ground.transitions.size(), 9) and can_skip():
			get_viewport().set_input_as_handled()
			skip_to(index)


func can_skip() -> bool:
	return OS.has_feature("editor") and not loading and not get_tree().paused \
		and director.startup_complete and not director.awaiting_death_choice \
		and not rig.get_glider().is_run_ended() and not rig.get_glider().freeze


func skip_to(index: int, approach_m := APPROACH_M, lateral_m := 0.0) -> void:
	if not can_skip() or index < 0 or index >= ground.transitions.size():
		return
	loading = true
	director.preview_run = true
	if director.is_awaiting_eon():
		director._on_eon_collected()
	var board := rig.get_glider()
	var target := Vector3(approach_m - ground.transitions[index], 0.0, lateral_m)
	if bosses.has_living_boss():
		bosses.reset_living_boss()
	for tower in BossDirector.BOSS_TOWER_INDEXES:
		bosses._defeated[tower] = ground.plan.tower_distances[tower - 1] < -target.x
	stream.clear_stream()
	var overlay := CanvasLayer.new()
	overlay.layer = 100
	var caption := Label.new()
	caption.position = Vector2(32, 136)
	caption.add_theme_color_override("font_color", Color("ffdfa2"))
	caption.add_theme_color_override("font_outline_color", Color.BLACK)
	caption.add_theme_constant_override("outline_size", 5)
	overlay.add_child(caption)
	add_child(overlay)
	get_tree().paused = true
	board.freeze = true
	target.y = ground.sample_height(target.x, target.z) + GliderPhysics.BASE_HEIGHT + 0.05
	board.teleport_to(target, PlayerRig.SPAWN_YAW_WEST)
	board.velocity = Vector3.ZERO
	ground.ensure_loaded_at(target)
	rig.get_follow_camera().reset_follow_state()
	rig.get_follow_camera().snap_follow_yaw(PlayerRig.SPAWN_YAW_WEST)
	rig.snap_camera_now()
	var deadline := Time.get_ticks_msec() + 30000
	while ground.spawn_progress() < 1.0 and Time.get_ticks_msec() < deadline:
		caption.text = "Loading transition %d   %d%%" % [index + 1, roundi(ground.spawn_progress() * 100)]
		await get_tree().process_frame
		if not is_inside_tree():
			return
	if ground.spawn_progress() < 1.0:
		push_warning("Transition preview timed out before every nearby collider was ready.")
	overlay.queue_free()
	board.freeze = false
	rig.snap_camera_now()
	get_tree().paused = false
	loading = false
