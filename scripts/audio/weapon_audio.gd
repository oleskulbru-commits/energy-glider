extends AudioStreamPlayer

## Player weapon layers. The rifle and shotgun keep their own muzzle players.
## One beam and one propulsion loop serve the whole volley, independent of upgrades.
const DIR := "res://assets/audio/weapons/"
const AIM_ENGAGE := [preload(DIR + "aim/engage.wav")]
const AIM_LOCK := [preload(DIR + "aim/lock.wav")]
const AIM_RELEASE := [preload(DIR + "aim/release.wav")]
const ACTION := [
	preload(DIR + "shotgun/action_1.wav"),
	preload(DIR + "shotgun/action_2.wav"),
	preload(DIR + "shotgun/action_3.wav"),
]
const PELLETS := [preload(DIR + "shotgun/pellets_1.wav"), preload(DIR + "shotgun/pellets_2.wav")]
const IGNITE := [preload(DIR + "laser/ignite.wav")]
const RELEASE := [preload(DIR + "laser/release.wav")]
const SEAR := [preload(DIR + "laser/sear_1.wav"), preload(DIR + "laser/sear_2.wav")]
const BEAM_GAIN_DB := 5.5
const BEAM_BOOST_GAIN_DB := 3.0
const STRIKE := [
	preload(DIR + "tesla/strike_1.wav"),
	preload(DIR + "tesla/strike_2.wav"),
	preload(DIR + "tesla/strike_3.wav"),
]
# Each pattern plays as a single voice, even for a long chain.
const LINKS_BY_HOPS := [
	[preload(DIR + "tesla/link_1.wav")],
	[preload(DIR + "tesla/link_2.wav")],
	[preload(DIR + "tesla/link_3.wav")],
]
const LAUNCH := [
	preload(DIR + "rocket/launch_1.wav"),
	preload(DIR + "rocket/launch_2.wav"),
	preload(DIR + "rocket/launch_3.wav"),
]
const DETONATE := [
	preload(DIR + "rocket/detonate_1.wav"),
	preload(DIR + "rocket/detonate_2.wav"),
	preload(DIR + "rocket/detonate_3.wav"),
]
const CRITICAL := [preload(DIR + "rifle/critical.wav")]
const REFRACT := [preload(DIR + "laser/refract.wav")]
const BURST_CUES := [&"launch", &"detonate", &"strike", &"link"]

@onready var _glider := $"../Glider" as GliderPlayer
@onready var _laser := $"../AutoLaser" as AutoLaser
@onready var _beam := _loop_player("Beam", preload(DIR + "laser/beam.wav"))
@onready var _motor := _rocket_motor()

var _missiles: Array[RocketMissile] = []
var _motor_pitch := 1.0
var _locked := false
var _last_frame := {}
var _takes := {}


func _ready() -> void:
	var hud := $"../GliderHUD" as GliderHUD
	hud.aim_engaged.connect(_cue.bind(&"aim_engage", AIM_ENGAGE, 0.0, 1.0, 0.09))
	hud.aim_locked.connect(_cue.bind(&"aim_lock", AIM_LOCK, 0.0, 1.0, 0.24))
	hud.aim_released.connect(_cue.bind(&"aim_release", AIM_RELEASE, -1.0, 1.0, 0.09))
	$"../AutoRifle/RifleAudio".critical_hit.connect(_critical)
	($"../AutoShotgun" as AutoShotgun).fired.connect(_on_shotgun)
	($"../AutoTesla" as AutoTesla).struck.connect(_on_struck)
	($"../AutoRocket" as AutoRocket).launched.connect(_on_launch)
	_laser.beam_started.connect(_on_beam)
	_glider.run_ended.connect(_stop_all)


func _loop_player(label: String, clip: AudioStream) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.name = label
	player.bus = bus
	player.stream = clip
	add_child(player)
	return player


func _rocket_motor() -> AudioStreamPlayer3D:
	var motor := AudioStreamPlayer3D.new()
	motor.name = "Motor"
	motor.bus = bus
	motor.stream = preload(DIR + "rocket/motor.wav")
	# Pan from the camera, but measure distance from the rider even when zoomed out.
	motor.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	add_child(motor)
	return motor


func _tier(family: StringName) -> float:
	var state := get_tree().get_first_node_in_group(&"run_upgrade_state") as RunUpgradeState
	return clampf((state.weapon_level(family) - 1) * 0.25, 0.0, 1.0) if state else 0.0


func _cue(key: StringName, clips: Array, db: float, pitch: float, gap_sec: float = 0.0) -> void:
	var frame := Engine.get_physics_frames()
	if _glider.is_run_ended():
		return
	if _last_frame.has(key):
		var ticks: int = frame - _last_frame[key]
		if ticks < maxi(1, ceili(gap_sec * Engine.physics_ticks_per_second)):
			return
		# Leave the opening transient intact when long tails overlap in a burst.
		if ticks < 0.25 * Engine.physics_ticks_per_second and key in BURST_CUES:
			db -= 3.5
	if not playing:
		play()
	var voices := get_stream_playback() as AudioStreamPlaybackPolyphonic
	var take: int = _takes.get(key, 0)
	voices.play_stream(clips[take % clips.size()], 0.0, db, pitch)
	_takes[key] = take + 1
	_last_frame[key] = frame


func _on_shotgun(follow_up: bool, critical: bool) -> void:
	# The cone resolves all hits together. The pellet recording includes the flight delay.
	var tier := _tier(UpgradeCatalog.FAMILY_SHOTGUN)
	var trim := -1.5 if follow_up else 0.0
	_cue(&"action", ACTION, -2.5 + trim, 1.0 + 0.12 * tier)
	_cue(&"pellets", PELLETS, -3.5 + trim, 1.0 - 0.1 * tier)
	if critical:
		_critical()


func _on_struck(hops: int, critical: bool) -> void:
	# The brief capacitor rise is baked into the bolt. Damage stays instantaneous.
	var tier := _tier(UpgradeCatalog.FAMILY_TESLA)
	_cue(&"strike", STRIKE, -1.0, 1.0 - 0.13 * tier, 0.05)
	if hops > 0:
		var pattern: Array = LINKS_BY_HOPS[mini(hops, LINKS_BY_HOPS.size()) - 1]
		_cue(&"link", pattern, -1.5, 1.0 + 0.04 * mini(hops, 4) + 0.08 * tier, 0.06)
	if critical:
		_critical()


func _critical() -> void:
	# All five weapons share one accent even when several hits resolve together.
	_cue(&"crit", CRITICAL, -4.5, 1.0, 0.1)


func _on_beam(beam: LaserBeam) -> void:
	# Connect before begin() deals its first tick, including one-hit kills.
	beam.impacted.connect(_on_sear)
	_set_lock(true)


func _on_sear(point: Vector3, critical: bool, hop: int) -> void:
	var distance := _glider.global_position.distance_to(point)
	var trim := -8.0 * smoothstep(6.0, AutoLaser.RANGE_M, distance)
	if hop == 0:
		_cue(&"sear", SEAR, -3.5 + trim, _beam.pitch_scale, 0.12)
	elif hop == 1:
		_cue(&"bounce", REFRACT, -9.0 + trim, _beam.pitch_scale, 0.15)
	if critical:
		_critical()


func _set_lock(active: bool) -> void:
	if active == _locked:
		return
	_locked = active
	if active:
		var tier := _tier(UpgradeCatalog.FAMILY_LASER)
		# The base beam is rendered at its intended pitch. Shift all three layers together.
		_beam.pitch_scale = lerpf(1.0, 1.065, tier)
		# Let the ignition carry short locks while the recorded beam ramps up.
		_cue(&"ignite", IGNITE, 8.0, _beam.pitch_scale, 0.18)
	else:
		_cue(&"release", RELEASE, 3.0, _beam.pitch_scale, 0.18)


func _on_launch(missile: RocketMissile) -> void:
	if _glider.is_run_ended():
		return
	_missiles.append(missile)
	missile.detonated.connect(_on_detonated.bind(missile))
	var tier := _tier(UpgradeCatalog.FAMILY_ROCKET)
	_motor_pitch = 1.0 + 0.13 * tier
	_cue(&"launch", LAUNCH, -0.5, 1.0 - 0.12 * tier, 0.05)


func _on_detonated(point: Vector3, critical: bool, missile: RocketMissile) -> void:
	if not _missiles.has(missile):
		return
	_missiles.erase(missile)
	var distance := _glider.global_position.distance_to(point)
	var trim := -6.5 * smoothstep(10.0, AutoRocket.RANGE_M, distance)
	_cue(&"detonate", DETONATE, -0.5 + trim, 1.0 - 0.1 * _tier(UpgradeCatalog.FAMILY_ROCKET), 0.065)
	if critical:
		_critical()


func _physics_process(delta: float) -> void:
	if _glider.is_run_ended():
		return
	_set_lock(_laser.has_active_beam())
	if _locked or _beam.playing:
		# The boost jet masks the beam. Smooth the extra gain with the existing fade.
		var beam_db := volume_db + BEAM_GAIN_DB
		if _glider.is_boost_active():
			beam_db += BEAM_BOOST_GAIN_DB
		_fade(_beam, db_to_linear(beam_db) if _locked else 0.0, delta)
	if _missiles.is_empty() and not _motor.playing:
		return
	var nearest := INF
	var source: RocketMissile
	for i in range(_missiles.size() - 1, -1, -1):
		var missile := _missiles[i]
		if not is_instance_valid(missile) or missile.is_queued_for_deletion():
			_missiles.remove_at(i)
			continue
		var distance := _glider.global_position.distance_to(missile.global_position)
		if distance < nearest:
			nearest = distance
			source = missile
	var gain := 0.0
	if source != null:
		# One spatial voice follows the nearest rocket, even in multi-shot bursts.
		_motor.global_position = source.global_position
		var pitch := _motor_pitch * lerpf(1.06, 0.79, smoothstep(2.0, 38.0, nearest))
		_motor.pitch_scale = lerpf(_motor.pitch_scale, pitch, 1.0 - exp(-18.0 * delta))
		gain = db_to_linear(volume_db - 1.5) * (1.0 - smoothstep(5.0, 95.0, nearest))
	_fade(_motor, gain, delta)


# AudioStreamPlayer and AudioStreamPlayer3D share these playback controls.
func _fade(player: Node, gain: float, delta: float) -> void:
	if not player.playing:
		if gain == 0.0:
			return
		player.volume_linear = 0.0
		player.play()
	player.volume_linear = lerpf(player.volume_linear, gain, 1.0 - exp(-32.0 * delta))
	if gain == 0.0 and player.volume_linear < 0.0005:
		player.stop()


func _stop_all() -> void:
	_last_frame.clear()
	_locked = false
	_missiles.clear()
	_beam.stop()
	_motor.stop()
	stop()
