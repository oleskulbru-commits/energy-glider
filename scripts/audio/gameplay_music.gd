class_name GameplayMusic
extends Node

const MUSIC_DIR := "res://assets/audio/music"
const CROSSFADE_SEC := 1.5
const COMBAT_TICK_SEC := 0.5
const DANGER_THRESHOLD := 6.0
const CALM_THRESHOLD := 2.0
const QUIET_SEC := 10.0
const CALM_HOLD_SEC := 6.0

# Relative to the menu and boss themes. The Music bus trims all three together.
@export_range(-80.0, 24.0, 0.5) var music_volume_db := -4.0
## Clear this track to restore the combat-driven playlists.
@export var fixed_track: AudioStream

var _run_player: AudioStreamPlayer
var _danger: AudioStreamPlayer
var _menu_theme: AudioStreamPlayer
var _menu_fade_in: Tween
var _active: AudioStreamPlayer
var _fade: Tween
var _boss_theme_playing := false
var _audible_while_paused := false
var _combat_timer: Timer
var _pressure := 0.0
var _hold_left := 0.0


func _ready() -> void:
	add_to_group("gameplay_music")
	process_mode = Node.PROCESS_MODE_PAUSABLE
	var eon := $"../EonDirector" as EonDirector
	eon.eon_collected.connect(_on_eon_collected)
	eon.attempt_started.connect(stop_run_music)
	var boss := $"../BossDirector" as BossDirector
	boss.theme_playing_changed.connect(_on_boss_theme_changed)

	if fixed_track != null:
		_run_player = _add_playlist("RunMusic", [fixed_track])
		return

	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_run_player = _add_folder_playlist("peaceful", rng)
	_danger = _add_folder_playlist("danger", rng)
	_combat_timer = Timer.new()
	_combat_timer.wait_time = COMBAT_TICK_SEC
	_combat_timer.timeout.connect(_tick_combat)
	add_child(_combat_timer)

	var stats := get_node_or_null("../RunDamageStats") as RunDamageStats
	if stats != null:
		stats.damage_recorded.connect(_add_pressure.bind(1.0))
		stats.kill_recorded.connect(_add_pressure.bind(1.0))
	var health := get_node_or_null("../PlayerRig/PlayerHealth") as PlayerHealth
	if health != null:
		health.damaged.connect(_on_player_damaged)
	var enemies := get_node_or_null("../PlayerRig/EnemyAudio") as EnemyAudio
	if enemies != null:
		enemies.cue_started.connect(_on_enemy_cue)


func _add_folder_playlist(folder: String, rng: RandomNumberGenerator) -> AudioStreamPlayer:
	var directory := MUSIC_DIR.path_join(folder)
	var files := ResourceLoader.list_directory(directory)
	files.sort()
	var tracks: Array[AudioStream] = []
	for file in files:
		if file.get_extension().to_lower() not in ["ogg", "mp3", "wav"]:
			continue
		var track := load(directory.path_join(file)) as AudioStream
		if track != null:
			tracks.append(track)
	if tracks.is_empty():
		push_warning("No music found in " + directory)
	# Randomize the start once per run, then play every track before repeating.
	var first := 0 if tracks.is_empty() else rng.randi_range(0, tracks.size() - 1)
	return _add_playlist(folder.capitalize(), tracks, first)


func _add_playlist(label: String, tracks: Array[AudioStream], first: int = 0) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = &"MusicUnderDialogue"
	player.name = label
	if not tracks.is_empty():
		var playlist := AudioStreamPlaylist.new()
		playlist.loop = true
		playlist.stream_count = tracks.size()
		for i in tracks.size():
			playlist.set_list_stream(i, tracks[(first + i) % tracks.size()])
		player.stream = playlist
	add_child(player)
	return player


func continue_menu_theme(theme: AudioStreamPlayer, fade_in: Tween) -> void:
	# Keep the original playback position. Leave _active empty so combat
	# cannot start a playlist before the E.O.N. is on board.
	_menu_theme = theme
	_menu_fade_in = fade_in
	theme.reparent(self, false)
	theme.bus = &"MusicUnderDialogue"
	theme.finished.connect(theme.queue_free)


func _on_eon_collected() -> void:
	if is_instance_valid(_menu_theme):
		_menu_fade_in.kill()
		if _menu_theme.playing:
			var fade := _menu_theme.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			fade.tween_property(_menu_theme, "volume_linear", 0.0, CROSSFADE_SEC).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
			fade.tween_callback(_menu_theme.queue_free)
		else:
			_menu_theme.queue_free()
		_menu_theme = null
	_menu_fade_in = null
	_reset_combat()
	_play(_run_player)


func _on_player_damaged(_amount: int) -> void:
	_add_pressure(4.0)


func _on_enemy_cue(cue: StringName, _at: Vector3) -> void:
	# Count attacks the pilot can dodge, even when neither side takes a hit.
	match cue:
		&"laser_warning", &"rocket_incoming", &"gun_burst", &"charger_charge":
			_add_pressure(2.0)


func _add_pressure(points: float) -> void:
	if _active == null or _pressure >= DANGER_THRESHOLD or _boss_theme_playing or get_tree().paused:
		return
	_pressure = minf(_pressure + points, DANGER_THRESHOLD)
	if _combat_timer.is_stopped():
		_combat_timer.start()


func _tick_combat() -> void:
	# Upgrade screens can keep the score playing while combat is frozen.
	if get_tree().paused or _boss_theme_playing:
		return
	_hold_left = maxf(0.0, _hold_left - COMBAT_TICK_SEC)
	if _active == _danger:
		if _pressure > CALM_THRESHOLD:
			_hold_left = QUIET_SEC
		elif _hold_left <= 0.0:
			_play(_run_player)
			_hold_left = CALM_HOLD_SEC
	elif _pressure >= DANGER_THRESHOLD and _hold_left <= 0.0:
		_play(_danger)
		_hold_left = QUIET_SEC
	# Lose one point per second. An occasional automatic kill is worth two.
	_pressure = maxf(0.0, _pressure - COMBAT_TICK_SEC)
	if _pressure == 0.0 and _hold_left == 0.0:
		_combat_timer.stop()


func _reset_combat() -> void:
	if _combat_timer != null:
		_combat_timer.stop()
	_pressure = 0.0
	_hold_left = 0.0


func _play(incoming: AudioStreamPlayer) -> void:
	if incoming == _active or incoming.stream == null:
		return
	if _fade != null:
		_fade.kill()
	var outgoing := _active
	_active = incoming
	incoming.process_mode = Node.PROCESS_MODE_INHERIT
	if not incoming.playing:
		incoming.volume_linear = 0.0
		incoming.play()
		incoming.stream_paused = _boss_theme_playing
	_fade = create_tween().set_parallel()
	_fade.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade.tween_property(incoming, "volume_linear", db_to_linear(music_volume_db), CROSSFADE_SEC)
	if outgoing != null:
		_fade.tween_property(outgoing, "volume_linear", 0.0, CROSSFADE_SEC).set_ease(Tween.EASE_IN)
		# Suspend the decoder and preserve the song position across encounters.
		_fade.chain().tween_callback(outgoing.set_process_mode.bind(Node.PROCESS_MODE_DISABLED))


func _on_boss_theme_changed(playing: bool) -> void:
	_boss_theme_playing = playing
	_sync_playback()


func set_audible_while_paused(audible: bool) -> void:
	_audible_while_paused = audible
	_sync_playback()


func _sync_playback() -> void:
	# Resuming from a menu must not restart the score underneath the boss.
	if _boss_theme_playing:
		process_mode = Node.PROCESS_MODE_DISABLED
	else:
		process_mode = Node.PROCESS_MODE_ALWAYS if _audible_while_paused else Node.PROCESS_MODE_PAUSABLE


func stop_run_music() -> void:
	_reset_combat()
	if _fade != null:
		_fade.kill()
	_run_player.stop()
	if _danger != null:
		_danger.stop()
	_active = null
