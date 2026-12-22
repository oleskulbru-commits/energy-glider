extends Node

## One relay hum follows the nearest upgrade stop. Menu sounds continue through
## the visit pause, while the radar stays on the HUD's gameplay clock.
signal cue_started(cue: StringName)

const DIR := "res://assets/audio/towers/"
const ENERGY := preload(DIR + "energy.wav")
const CLIPS := {
	&"approach": preload(DIR + "approach.wav"),
	&"activate": preload(DIR + "activate.wav"),
	&"connect": preload(DIR + "connect.wav"),
	&"open": preload(DIR + "open.wav"),
	&"select": preload(DIR + "select.wav"),
	&"select_b": preload(DIR + "select_b.wav"),
	&"reroll": preload(DIR + "reroll.wav"),
	&"confirm": preload(DIR + "confirm.wav"),
	&"complete": preload(DIR + "complete.wav"),
	&"common": preload(DIR + "common.wav"),
	&"uncommon": preload(DIR + "uncommon.wav"),
	&"rare": preload(DIR + "rare.wav"),
	&"epic": preload(DIR + "epic.wav"),
	&"legendary": preload(DIR + "legendary.wav"),
	&"weapon": preload(DIR + "weapon.wav"),
	&"boost": preload(DIR + "boost.wav"),
	&"discovery": preload(DIR + "discovery.wav"),
	&"scan": preload(DIR + "scan.wav"),
	&"failed": preload(DIR + "failed.wav"),
	&"located": preload(DIR + "located.wav"),
	&"shield_on": preload(DIR + "shield_on.wav"),
	&"shield_break": preload(DIR + "shield_break.wav"),
	&"garrison": preload(DIR + "garrison.wav"),
	&"bonus": preload(DIR + "bonus.wav"),
	&"dawn": preload(DIR + "dawn.wav"),
}
const RARITIES := [
	UpgradeCatalog.RARITY_COMMON, UpgradeCatalog.RARITY_UNCOMMON, UpgradeCatalog.RARITY_RARE,
	UpgradeCatalog.RARITY_EPIC, UpgradeCatalog.RARITY_LEGENDARY,
]
const HUM_RADIUS := 125.0
const APPROACH_RADIUS := 95.0
const SHIELD_RADIUS := 70.0

@onready var _board := $"../PlayerRig/Glider" as GliderPlayer
@onready var _menu := $"../UpgradeTowerMenu" as UpgradeTowerMenu
@onready var _state := $"../RunUpgradeState" as RunUpgradeState
@onready var _director := $"../EonDirector" as EonDirector
@onready var _ui := _polyphonic("Console", &"UI")
@onready var _world := _polyphonic("Relay", &"SFX")

@onready var _radar := AudioStreamPlayer.new()
@onready var _hum := AudioStreamPlayer3D.new()
var _nearest: UpgradeTower
var _refresh := 0.0
var _approached := {}
var _shields := {}
var _alternate := false
var _visit: Tween
var _clear: Tween


func _ready() -> void:
	_hum.name = "Energy"
	_hum.bus = &"SFX"
	_hum.stream = ENERGY
	_hum.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	_hum.volume_linear = 0.0
	add_child(_hum)
	_radar.name = "Radar"
	_radar.bus = &"UI"
	_radar.volume_db = -5.0
	_radar.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(_radar)
	_menu.visit_opened.connect(_open)
	_menu.selection_changed.connect(_select)
	_menu.offers_rerolled.connect(_play.bind(&"reroll"))
	_menu.visit_confirmed.connect(_confirm)
	_menu.closed.connect(_closed)
	$"../PlayerRig/GliderHUD".bonus_radar_changed.connect(_radar_changed)
	$"../BonusTowerGarrison".garrison_cleared.connect(_cleared)
	_board.boost_unlocked.connect(_play.bind(&"boost"))
	_board.run_ended.connect(_reset)
	_director.attempt_started.connect(_reset)


func _polyphonic(label: String, bus_name: StringName) -> AudioStreamPlayer:
	var voice := AudioStreamPlayer.new()
	voice.name = label
	voice.bus = bus_name
	voice.volume_db = -6.0
	voice.stream = AudioStreamPolyphonic.new()
	voice.stream.polyphony = 8
	add_child(voice)
	return voice


func _play(cue: StringName, world := false, trim := 0.0) -> void:
	if _board.is_run_ended():
		return
	var player := _world if world else _ui
	if not player.playing:
		player.play()
	var voices := player.get_stream_playback() as AudioStreamPlaybackPolyphonic
	if voices.play_stream(CLIPS[cue], 0.0, trim) != AudioStreamPlaybackPolyphonic.INVALID_ID:
		cue_started.emit(cue)


func _process(delta: float) -> void:
	if _board.is_run_ended():
		return
	var gain := 0.0
	if not _menu.is_open():
		_refresh -= delta
		if _refresh <= 0.0:
			_refresh = 0.10
			_find_nearest()
		if is_instance_valid(_nearest):
			var point := _nearest.global_position
			_hum.global_position = point + Vector3.UP * 6.0
			var distance := _board.global_position.distance_to(point)
			gain = db_to_linear(-6.0) * (1.0 - smoothstep(18.0, HUM_RADIUS, distance))
	if gain <= 0.0 and not _hum.playing:
		return
	if not _hum.playing:
		_hum.play()
	_hum.volume_linear = lerpf(_hum.volume_linear, gain, 1.0 - exp(-6.0 * delta))
	if gain <= 0.0 and _hum.volume_linear < 0.0005:
		_hum.stop()


func _find_nearest() -> void:
	_nearest = null
	var best := HUM_RADIUS * HUM_RADIUS
	for node in get_tree().get_nodes_in_group(&"upgrade_tower"):
		var tower := node as UpgradeTower
		if tower == null or not tower.is_upgrade_stop() or tower.is_queued_for_deletion():
			continue
		var distance := _board.global_position.distance_squared_to(tower.global_position)
		if distance < best:
			best = distance
			_nearest = tower
	if _nearest == null or not _director.has_collected_eon():
		return
	var index := _nearest.tower_index
	if _state.has_visited_this_life(index):
		return
	if best <= APPROACH_RADIUS * APPROACH_RADIUS and not _approached.has(index):
		_approached[index] = true
		_play(&"approach", true)
	# Shields exist as soon as the world streams in. Only sound them on approach.
	if _nearest.is_bonus and best <= SHIELD_RADIUS * SHIELD_RADIUS and not _shields.has(index):
		var shield := _nearest.get_node_or_null(BonusTowerShield.NODE_NAME) as BonusTowerShield
		if shield != null and shield.is_shield_active():
			_shields[index] = true
			_play(&"shield_on", true)


func _cleared(tower: UpgradeTower) -> void:
	if _board.is_run_ended():
		return
	var distance := _board.global_position.distance_to(tower.global_position)
	if distance < HUM_RADIUS:
		_play(&"shield_break", true, -10.0 * smoothstep(30.0, HUM_RADIUS, distance))
	_clear = create_tween()
	_clear.tween_callback(_play.bind(&"garrison")).set_delay(0.90)


func _radar_changed(phase: int, failed: bool) -> void:
	_radar.stop()
	if phase == GliderHUD.RADAR_IDLE or _board.is_run_ended():
		return
	var cue: StringName
	match phase:
		GliderHUD.RADAR_PING:
			cue = &"discovery"
		GliderHUD.RADAR_SCAN:
			cue = &"scan"
		GliderHUD.RADAR_TYPE:
			cue = &"failed" if failed else &"located"
		_:
			return
	_radar.stream = CLIPS[cue]
	_radar.play()
	cue_started.emit(cue)


func _open(tower: UpgradeTower, arrival_reward: StringName) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_approached[tower.tower_index] = true
	_alternate = false
	if _visit:
		_visit.kill()
	_play(&"activate", true)
	_visit = create_tween()
	_visit.tween_callback(_play.bind(&"connect", true)).set_delay(0.25)
	_visit.tween_callback(_play.bind(&"open")).set_delay(0.16)
	if arrival_reward == &"overcharged_thrusters":
		_visit.tween_callback(_play.bind(&"boost")).set_delay(0.42)
	elif _state.keep_going_rewards.is_extra_upgrade(arrival_reward):
		_visit.tween_callback(_play.bind(UpgradeCatalog.rarity_of(arrival_reward))).set_delay(0.42)


func _select() -> void:
	_play(&"select_b" if _alternate else &"select", false, -1.5)
	_alternate = not _alternate


func _confirm(upgrades: Array[StringName], bonus: bool, dawn: bool) -> void:
	if _visit:
		_visit.kill()
	_play(&"confirm")
	_visit = create_tween()
	# Extra Choices can grant multiple cards at once. Keep one rarity accent
	# and a separate mechanical lock for any newly acquired weapon.
	var highest := -1
	var weapon := false
	for id in upgrades:
		if UpgradeCatalog.is_weapon_unlock(id):
			weapon = true
		else:
			highest = maxi(highest, RARITIES.find(UpgradeCatalog.rarity_of(id)))
	if highest >= 0:
		_visit.tween_callback(_play.bind(RARITIES[highest])).set_delay(0.19)
	if weapon:
		_visit.tween_callback(_play.bind(&"weapon")).set_delay(0.46 if highest >= 0 else 0.19)
	if bonus and not upgrades.is_empty():
		_visit.tween_callback(_play.bind(&"bonus")).set_delay(0.82)
	else:
		_visit.tween_callback(_play.bind(&"complete")).set_delay(0.74)
	if dawn:
		_visit.tween_callback(_play.bind(&"dawn", true)).set_delay(0.38)


func _closed() -> void:
	process_mode = Node.PROCESS_MODE_INHERIT
	_refresh = 0.0


func _reset() -> void:
	if _visit:
		_visit.kill()
	if _clear:
		_clear.kill()
	_nearest = null
	_approached.clear()
	_shields.clear()
	_refresh = 0.0
	_hum.stop()
	_hum.volume_linear = 0.0
	_radar.stop()
	_world.stop()
	_ui.stop()
	_closed()
