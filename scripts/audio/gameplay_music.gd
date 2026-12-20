class_name GameplayMusic
extends Node

const MUSIC_DIR := "res://assets/audio/music"
const CROSSFADE_SEC := 1.5

@export_range(-80.0, 24.0, 0.5) var music_volume_db := -18.0

var _peaceful: AudioStreamPlayer
var _danger: AudioStreamPlayer
var _active: AudioStreamPlayer
var _fade: Tween
var _boss_theme_playing := false
var _audible_while_paused := false


func _ready() -> void:
	add_to_group("gameplay_music")
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_peaceful = _add_playlist("peaceful")
	_danger = _add_playlist("danger")

	var eon := $"../EonDirector" as EonDirector
	eon.eon_collected.connect(_play.bind(_danger))
	# Try Again can skip weapon selection when the player keeps their weapons.
	eon.attempt_started.connect(start_run_music)
	var boss := $"../BossDirector" as BossDirector
	boss.theme_playing_changed.connect(_on_boss_theme_changed)


func _add_playlist(folder: String) -> AudioStreamPlayer:
	var directory := MUSIC_DIR.path_join(folder)
	var files := ResourceLoader.list_directory(directory)
	files.sort()
	var playlist := AudioStreamPlaylist.new()
	playlist.loop = true
	for file in files:
		if file.get_extension().to_lower() not in ["ogg", "mp3", "wav"]:
			continue
		var track := load(directory.path_join(file)) as AudioStream
		if track != null:
			playlist.stream_count += 1
			playlist.set_list_stream(playlist.stream_count - 1, track)
	var player := AudioStreamPlayer.new()
	player.bus = &"MusicUnderDialogue"
	player.name = folder.capitalize()
	if playlist.stream_count > 0:
		player.stream = playlist
	else:
		push_warning("No music found in " + directory)
	add_child(player)
	return player


func start_run_music() -> void:
	_play(_peaceful)


func _play(incoming: AudioStreamPlayer) -> void:
	if incoming == _active or incoming.stream == null:
		return
	if _fade != null:
		_fade.kill()
	var outgoing := _active
	_active = incoming
	if not incoming.playing:
		incoming.volume_linear = 0.0
		incoming.play()
		incoming.stream_paused = _boss_theme_playing
	if outgoing == null:
		incoming.volume_db = music_volume_db
		return
	_fade = create_tween().set_parallel()
	_fade.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_fade.tween_property(incoming, "volume_linear", db_to_linear(music_volume_db), CROSSFADE_SEC)
	_fade.tween_property(outgoing, "volume_linear", 0.0, CROSSFADE_SEC).set_ease(Tween.EASE_IN)
	_fade.chain().tween_callback(outgoing.stop)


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
	if _fade != null:
		_fade.kill()
	_peaceful.stop()
	_danger.stop()
	_active = null
