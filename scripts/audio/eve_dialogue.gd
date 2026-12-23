extends Node

## Narrative for the first eight westbound towers. Only clock time drives sunset.
const Playback := preload("res://scripts/audio/eve_playback.gd")
const P := Playback.Priority
const SCAN_INTERVAL := 0.25
const HEALTH_CRITICAL := 0.22
const POWER_LOW := 0.20
const POWER_CRITICAL := 0.10

@onready var _board := $"../PlayerRig/Glider" as GliderPlayer
@onready var _health := $"../PlayerRig/PlayerHealth" as PlayerHealth
@onready var _sun := $"../DayNightCycle" as DayNightCycle
@onready var _boss := $"../BossDirector" as BossDirector
@onready var _level := $"../LevelProgress" as LevelProgress
@onready var _eon := $"../EonDirector" as EonDirector

@onready var voice := Playback.new()
var _active := false
var _visited := {}
var _crawler_seen := false
var _drone_seen := false
var _drone_near := false
var _scan := 0.0
var _last_hp := 1.0
var _power := 1.0
var _reserve := 0.0
var _low_power := false
var _sunset_stage := 0
var _at_speed := false
var _air_time := 0.0
var _kills: Array[float] = []
var _last_hit := -10.0
var _next_emote := 0.0


func _ready() -> void:
	voice.name = "Eve"
	add_child(voice)
	voice.spoken.connect(_spoken)
	_eon.eon_collected.connect(_pickup)
	_eon.attempt_started.connect(_restart)
	_level.level_changed.connect(_on_level_changed)
	_board.run_ended.connect(_end)
	_board.jumped.connect(_jump)
	_board.landed.connect(_land)
	_health.damaged.connect(_damaged)
	_health.health_changed.connect(_health_changed)
	_sun.dusk.connect(_nightfall)
	_sun.dawn.connect(_dawn)
	_boss.boss_spawned.connect(_boss_reveal)
	$"../UpgradeTowerMenu".visit_finished.connect(_visit)
	$"../RunDamageStats".kill_recorded.connect(_kill)
	$"../PlayerRig/EnemyAudio".cue_started.connect(_enemy_cue)


func _restart() -> void:
	voice.reset()
	_active = false
	_visited.clear()
	_kills.clear()
	_drone_near = false
	_drone_seen = false
	_crawler_seen = false
	_low_power = false
	_sunset_stage = 0
	_at_speed = false
	_air_time = 0.0
	_next_emote = 0.0
	_last_hit = -10.0
	if _eon.retry_count > 0:
		voice.request(&"retry", P.STORY)


func _pickup() -> void:
	if _active:
		return
	_active = true
	_last_hp = _health.get_ratio()
	_power = _board.get_charge_ratio()
	_reserve = _board.get_battery_ratio()
	voice.request(&"eon", P.STORY, 4.0)


func _end() -> void:
	_active = false
	voice.reset()
	if _board.get_end_reason() == "death":
		# Lethal damage gets one fatal cry. Other deaths can still use a spoken line.
		if _health.get_current() > 0 and voice.rng.randf() < 0.5:
			voice.request(&"death", P.STORY)
		else:
			voice.react(&"fatal")


func _visit(index: int, bonus: bool, picked: StringName) -> void:
	if not _active:
		return
	if not bonus and index >= 1 and index <= 7 and not _visited.has(index):
		_visited[index] = true
		# Drones enter the stream only after tower four. Wait until one appears.
		if index != 4:
			voice.request(StringName("tower_%d" % index), P.TOWER, 21.0)
			return
	if picked != &"" and not _tense():
		var rare := UpgradeCatalog.rarity_of(picked) in [
			UpgradeCatalog.RARITY_RARE, UpgradeCatalog.RARITY_EPIC, UpgradeCatalog.RARITY_LEGENDARY,
		]
		voice.request(&"rare" if rare else &"upgrade", P.UPGRADE, 0.0, 0.75 if rare else 0.42)


func _boss_reveal(boss: Node) -> void:
	if not _active or not boss is SunEater or boss.tower_index != 8:
		return
	boss.died.connect(_victory, CONNECT_ONE_SHOT)
	voice.cancel(&"tower_7")
	# Let the creature break the sand before the pilot reacts.
	voice.request(&"reveal", P.STORY, 6.0, 1.0, SunEater.ASCENT_SEC * 0.55)


func _victory() -> void:
	voice.cancel(&"reveal")
	if _active:
		voice.request(&"victory", P.STORY, 6.0, 1.0, 0.45)


func _dawn() -> void:
	_sunset_stage = 0
	for cue in [&"sunset", &"last_light", &"night", &"pursuit"]:
		voice.cancel(cue)


func _nightfall() -> void:
	voice.cancel(&"sunset")
	voice.cancel(&"last_light")
	if _active:
		voice.request(&"night", P.STORY, 7.0)


func _daylight() -> void:
	if _sun.is_night():
		return
	var left := (_sun.get_day_fraction() - _sun.time_normalized) * _sun.get_full_cycle_sec()
	if _sunset_stage < 2 and left <= 10.0:
		_sunset_stage = 2
		voice.cancel(&"sunset")
		voice.request(&"last_light", P.ENCOUNTER, maxf(0.1, left - 3.0), 0.78)
	elif _sunset_stage == 0 and left <= 45.0:
		_sunset_stage = 1
		voice.request(&"sunset", P.ENCOUNTER, 15.0)


func _check_power() -> void:
	# The night reserve starts empty. Only warn on a falling edge, or when
	# the thruster itself runs low and the reserve can't sustain it.
	var now := _board.get_charge_ratio()
	var reserve := _board.get_battery_ratio()
	var depleted := _reserve > POWER_CRITICAL and reserve <= POWER_CRITICAL
	var low := _reserve > POWER_LOW and reserve <= POWER_LOW
	var weak := reserve <= POWER_LOW
	if depleted or (weak and _power > POWER_CRITICAL and now <= POWER_CRITICAL):
		_low_power = true
		voice.cancel(&"low")
		voice.request(&"empty", P.WARNING, 2.0)
	elif low or (weak and _power > POWER_LOW and now <= POWER_LOW):
		_low_power = true
		# Don't start a sentence if continued boost is about to trigger "empty".
		voice.request(&"low", P.ENCOUNTER, 2.0, 1.0, 0.65)
	if now > POWER_CRITICAL and (reserve > POWER_CRITICAL or _board.is_solar_charging()):
		voice.cancel(&"empty")
	if now > POWER_LOW and (reserve > POWER_LOW or _board.is_solar_charging()):
		voice.cancel(&"low")
	if _low_power and now >= 0.45 and _board.is_solar_charging():
		_low_power = false
		voice.request(&"sun", P.UPGRADE, 0.0, 0.6)
	_power = now
	_reserve = reserve


func _damaged(amount: int) -> void:
	if amount <= 0 or _health.get_current() <= 0:
		return
	_last_hit = voice.clock
	var critical := _health.get_ratio() <= HEALTH_CRITICAL and _last_hp > HEALTH_CRITICAL
	voice.cancel(&"hurt")
	voice.groan(amount >= 8 or critical)
	if not _active:
		return
	if critical:
		voice.request(&"critical", P.WARNING, 3.0)
	elif amount >= 8:
		voice.request(&"hurt", P.COMBAT, 1.1, 0.4)


func _health_changed(hp: int, maximum: int) -> void:
	var now := float(hp) / maxf(maximum, 1)
	if now > HEALTH_CRITICAL:
		voice.cancel(&"critical")
	if _active and _last_hp < 0.5 and now >= 0.5:
		# Tower heals arrive just before the menu pauses gameplay.
		_recovered.call_deferred()
	_last_hp = now


func _recovered() -> void:
	if not _active or get_tree().paused or _health.get_ratio() < 0.5:
		return
	if voice.rng.randf() < 0.5:
		voice.request(&"recovery", P.UPGRADE)
	else:
		_emote(&"relief", 0.8)


func _kill() -> void:
	if not _active or _tense():
		return
	while not _kills.is_empty() and voice.clock - _kills.front() > 4.0:
		_kills.pop_front()
	_kills.append(voice.clock)
	if _kills.size() >= 6:
		_kills.clear()
		voice.request(&"kills", P.COMBAT, 0.0, 0.45)


func _enemy_cue(cue: StringName, at: Vector3) -> void:
	if not _active:
		return
	match cue:
		&"laser_warning", &"rocket_incoming":
			if _drone_seen:
				voice.request(&"targeted", P.COMBAT, 0.0, 0.45)
		&"rocket_impact", &"leaper_land":
			var distance := at.distance_to(_board.global_position)
			if distance > 4.0 and distance < 10.0 and voice.clock - _last_hit > 0.5:
				_emote(&"near", 0.46)
		&"claw_warning":
			if _sun.is_night():
				if voice.rng.randf() < 0.32:
					_emote(&"scream", 1.0)
				else:
					voice.request(&"pursuit", P.COMBAT, 0.0, 0.68)


func _spoken(cue: StringName) -> void:
	# An encounter can pass during the quiet period. Count it only if heard.
	if cue == &"crawler":
		_crawler_seen = true
	elif cue in [&"drone", &"tower_4"]:
		_drone_seen = true


func _on_level_changed(level: int) -> void:
	# A queued introduction can play before the next enemy scan.
	if level != 1:
		voice.cancel(&"crawler")


func _enemies() -> void:
	var crawlers := 0
	var close := 0
	var drones := false
	var hunting := false
	var origin := _board.global_position
	for node in get_tree().get_nodes_in_group(&"swarm_pill"):
		var enemy := node as SwarmPill
		if enemy == null or not enemy.is_alive() or enemy.is_queued_for_deletion():
			continue
		var d := origin.distance_squared_to(enemy.global_position)
		if enemy is CombatDrone:
			if d < 165.0 * 165.0:
				drones = true
		elif d < 36.0 * 36.0:
			if enemy is NightScarab:
				hunting = true
			elif not (enemy is LeaperPill or enemy is SunEater or enemy is SunEaterFinger):
				crawlers += 1
				if d < 7.0 * 7.0:
					close += 1
	if not drones and _drone_near:
		voice.cancel(&"tower_4")
		voice.cancel(&"drone")
	elif drones and not _drone_seen:
		var intro := _level.get_current_level() >= CombatDrone.DRONE_MIN_LEVEL
		voice.request(&"tower_4" if intro else &"drone", P.ENCOUNTER, 14.0)
	elif drones and not _drone_near:
		voice.request(&"drone", P.COMBAT, 0.0, 0.52)
	_drone_near = drones
	var crawler_intro := not _crawler_seen and _level.get_current_level() == 1
	if crawlers == 0 and crawler_intro:
		voice.cancel(&"crawler")
	if hunting and _sun.is_night():
		voice.request(&"pursuit", P.COMBAT, 0.0, 0.035)
		_emote(&"breath", 0.025)
	elif crawlers > 0 and crawler_intro:
		voice.request(&"crawler", P.ENCOUNTER, 9.0)
	elif close >= 3:
		voice.request(&"surrounded", P.COMBAT, 0.0, 0.05)
	elif crawlers >= 8:
		voice.request(&"swarm", P.COMBAT, 0.0, 0.025)


func _tense() -> bool:
	return (_sun.is_night() or _sunset_stage > 0 or _boss.has_living_boss()
		or _level.get_current_level() >= 8 or _health.get_ratio() < 0.35)


func _emote(cue: StringName, chance: float) -> void:
	if voice.clock < _next_emote or voice.reaction.playing:
		return
	voice.react(cue, chance)
	if voice.reaction.playing:
		_next_emote = voice.clock + voice.rng.randf_range(12.0, 23.0)


func _jump() -> void:
	if _active:
		_emote(&"effort", 0.32)


func _land(speed: float) -> void:
	_air_time = 0.0
	if _active and speed >= GliderPhysics.CONTACT_DAMAGE_SPEED_SOFT:
		_emote(&"landing", 0.45)


func _process(delta: float) -> void:
	if not _active:
		return
	_scan -= delta
	if _scan > 0.0:
		return
	_scan = SCAN_INTERVAL
	_check_power()
	_daylight()
	_enemies()
	var fast := _board.get_horizontal_speed() >= 0.82 * GliderPhysics.hard_speed_cap(_board.get_speed_bonus())
	if fast and not _at_speed and not _tense():
		if voice.rng.randf() < 0.75:
			voice.request(&"speed", P.TRAVEL, 0.0, 0.55)
		else:
			_emote(&"laugh", 0.55)
	_at_speed = fast
	if _board.is_grounded():
		_air_time = 0.0
	else:
		_air_time += SCAN_INTERVAL
		if _air_time == 1.0 and _board.get_clearance() > 4.0 and not _tense():
			voice.request(&"air", P.TRAVEL, 0.0, 0.36)
