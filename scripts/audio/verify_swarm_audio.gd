extends SceneTree

## godot --headless --script res://scripts/audio/verify_swarm_audio.gd
const RIG := preload("res://scenes/player/player_rig.tscn")
const LEAPER := preload("res://scenes/enemies/leaper_pill.tscn")

class Ridge extends TerrainManager:
	var height := 0.0
	var samples := 0

	func _ready() -> void:
		add_to_group(&"terrain_manager")
		set_process(false)

	func sample_height(x: float, _z: float) -> float:
		samples += 1
		return height if absf(x - 30.0) < 6.0 else 0.0

var _failed := false
var _mix: EnemyAudio
var _board: GliderPlayer


func _check(condition: bool, message: String) -> void:
	if not condition:
		push_error(message)
		_failed = true


func _active(cue: StringName) -> Array:
	return _mix._voices.filter(func(v): return v.cue == cue and not v.fading)


func _advance(steps := 12) -> void:
	for i in steps:
		_mix._process(0.08)


func _check_pack() -> void:
	var terrain := Ridge.new()
	current_scene.add_child(terrain)
	terrain.height = 7.0
	var pack: Array[SwarmPill] = []
	for i in 72:
		var bug := SwarmPill.new()
		current_scene.add_child(bug)
		bug.add_to_group(&"swarm_crawler")
		bug.position = Vector3(60.0, 0.0, i % 7 - 3)
		EnemyAudio.follow(bug, &"crawler_scuttle")
		pack.append(bug)
	pack[0].velocity = Vector3.LEFT * 6.0
	_advance()
	_check(_active(&"swarm_rush").is_empty(), "Idle insects counted as a moving pack")
	for bug in pack:
		bug.velocity = Vector3.LEFT * 6.0
	_advance()
	_check(_active(&"crawler_scuttle").is_empty(), "Distant individual footsteps")
	_check(_active(&"swarm_rush").size() == 1 and _active(&"swarm_detail").size() == 1,
		"A pack behind a dune should share two audible loops")
	var hidden := _mix._swarm.gain_for(&"swarm_rush")
	var muffled := _mix._swarm.gain_for(&"swarm_detail")
	_check(hidden > 0.4 and _mix._swarm.global_position.x > 55.0, "Missing directional approach")
	terrain.height = 0.0
	terrain.samples = 0
	_advance()
	_check(terrain.samples <= 9 * 12, "Ridge check scaled with insect count")
	_check(_mix._swarm.gain_for(&"swarm_detail") > muffled * 5.0
		and _mix._swarm.gain_for(&"swarm_rush") > hidden, "No reveal when the ridge cleared")
	var open := _mix._swarm.gain_for(&"swarm_rush")
	EnemyAudio.follow(pack[0], &"leaper_charge")
	_advance(2)
	_check(_mix._swarm.gain_for(&"swarm_rush") < open * 0.6, "Pack should make room for warnings")
	for bug in pack:
		bug.position.x = -14.0
	_advance()
	_check(_mix._swarm.global_position.x < -12.0, "Pack did not cross to the other side")
	_check(_active(&"crawler_scuttle").size() == 3 and _active(&"crawler_call").size() == 1,
		"Expected three individual scuttles and one nearby caller")
	_mix._silence()
	for bug in pack:
		bug.garrisoned = true
	_advance(2)
	_check(_active(&"swarm_rush").is_empty() and _active(&"crawler_scuttle").is_empty(),
		"Old approach leaked into a new run with an idle garrison")
	for bug in pack:
		bug.garrisoned = false
	_advance(4)
	_check(_active(&"swarm_rush").size() == 1, "Approach did not restart")
	for bug in pack:
		bug.apply_stun(3.0)
	_advance(18)
	_check(_active(&"swarm_rush").is_empty() and _active(&"swarm_detail").is_empty(),
		"Pack kept moving after being stunned")
	for bug in pack:
		bug.free()
	terrain.free()
	_mix._silence()


func _check_species() -> void:
	var charger := ChargerPill.new()
	current_scene.add_child(charger)
	charger.configure(null, _board)
	charger.position = Vector3.RIGHT * 19.0
	charger._update_chase(0.1)
	charger.position.x = 18.4
	charger._update_chase(0.1)
	_check(_active(&"charger_windup").size() == 1 and not charger._aggro_latched,
		"Missing advance warning or premature charge")
	charger.position.x = 14.9
	charger._update_chase(0.1)
	_check(_active(&"charger_windup").is_empty() and _active(&"charger_charge").size() == 1
		and charger.chase_speed_mult == 2.0, "Charge should take over at 15 m")
	var leaper := LEAPER.instantiate() as LeaperPill
	current_scene.add_child(leaper)
	leaper.position = Vector3.RIGHT * 225.0
	leaper.configure(null, _board)
	_check(_active(&"leaper_spawn").size() == 1, "Missing leaper emergence at spawn distance")
	leaper.position.x = 16.0
	leaper._on_spawn_finished()
	leaper.velocity = Vector3.LEFT * 6.0
	_advance(2)
	_check(_active(&"leaper_run").size() == 1, "Missing leaper movement")
	leaper._begin_charge()
	var warnings := _active(&"leaper_charge")
	_check(warnings.size() == 1 and warnings[0].emitter == leaper,
		"Leaper warning should follow the preparing leaper")
	for take: AudioStreamWAV in EnemyAudio.INSECT_CLIPS[&"leaper_charge"]:
		_check(take.loop_mode == AudioStreamWAV.LOOP_DISABLED and take.get_length() <= leaper._charge_duration,
			"Leaper warning should finish before takeoff")
	_advance(2)
	_check(_active(&"leaper_run").is_empty(), "Leaper ground sound during jump preparation")
	leaper._begin_leap()
	var jumps := _active(&"leaper_jump")
	_check(jumps.size() == 1 and not jumps[0].attached, "Takeoff should stay at the launch point")
	_advance(2)
	_check(_active(&"leaper_fly").size() == 1, "Missing airborne leaper sound")
	leaper.repel_from_shield(_board.global_position)
	leaper._physics_process(1.0 / 60.0)
	_advance(2)
	_check(_active(&"leaper_fly").is_empty(), "Flight sound continued after shield knockback")
	for bug: SwarmPill in [charger, leaper]:
		var species := "charger" if bug == charger else "leaper"
		bug.take_damage(1)
		bug.take_damage(999)
		for suffix in ["_hurt", "_death"]:
			var voices := _active(StringName(species + suffix))
			_check(voices.size() == 1 and not voices[0].attached, "Missing " + species + suffix)
	_mix._silence()


func _initialize() -> void:
	await process_frame
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var rig := RIG.instantiate() as PlayerRig
	world.add_child(rig)
	_board = rig.get_glider()
	_board.position = Vector3.ZERO
	_mix = rig.get_node("EnemyAudio")
	for cue: StringName in EnemyAudio.INSECT_CLIPS:
		var takes: Array = EnemyAudio.INSECT_CLIPS[cue]
		var previous: AudioStreamWAV
		for take: AudioStreamWAV in takes:
			_check(take.mix_rate == 48000 and take.format == AudioStreamWAV.FORMAT_16_BITS
				and not take.stereo and take.get_length() > 0.0, "Invalid clip for " + cue)
			var next := _mix._select_take(cue, takes)
			_check(next != previous, "Repeated take for " + cue)
			previous = next
	_check_pack()
	_check_species()
	await process_frame
	world.queue_free()
	await create_timer(0.2).timeout
	if not _failed:
		print("Swarm audio OK")
	quit(int(_failed))
