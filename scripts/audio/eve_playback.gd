extends Node

signal spoken(cue: StringName)

## Single speaker. Queued lines expire when they no longer match the action.
enum Priority { STORY, WARNING, ENCOUNTER, TOWER, COMBAT, UPGRADE, TRAVEL }

const DIR := "res://assets/audio/dialogue/eve"
const GAP := 20.0
const GROAN_ONSET_SEC := 0.22
const COOLDOWNS := {
	Priority.COMBAT: Vector2(45, 90),
	Priority.UPGRADE: Vector2(30, 60),
	Priority.TRAVEL: Vector2(90, 180),
}
# Pick the first performance from these takes, then finish the usual shuffle bag.
const FIRST := {
	&"eon": [preload(DIR + "/eon_1.wav"), preload(DIR + "/eon_4.wav")],
	&"reveal": [preload(DIR + "/reveal_1.wav")],
	&"tower_4": [preload(DIR + "/tower_4_1.wav")],
}

@onready var speech := AudioStreamPlayer.new()
@onready var reaction := AudioStreamPlayer.new()
var clock := 0.0
var rng := RandomNumberGenerator.new()
var _pools: Dictionary = {}
var _remaining: Dictionary = {}
var _last: Dictionary = {}
var _pending: Array[Dictionary] = []
var _cooldowns: Dictionary = {}
var _next_line := 0.0
var _next_reaction := 0.0
var _hits: Array[StringName] = []
var _groaning := false
var _priority := Priority.TRAVEL
var _music_bus := -1


func _ready() -> void:
	for player in [speech, reaction]:
		player.bus = &"Dialogue"
		add_child(player)
	_music_bus = AudioServer.get_bus_index(&"MusicUnderDialogue")
	# Each file is named <cue>_<take>.wav, including compound cues like tower_1.
	var files := ResourceLoader.list_directory(DIR)
	files.sort()
	for file in files:
		if file.get_extension() != "wav":
			continue
		var cue := StringName(file.get_basename().rsplit("_", true, 1)[0])
		if not _pools.has(cue):
			_pools[cue] = []
		_pools[cue].append(load(DIR.path_join(file)))


func _exit_tree() -> void:
	if _music_bus >= 0:
		AudioServer.set_bus_volume_db(_music_bus, 0.0)


func reset() -> void:
	speech.stop()
	reaction.stop()
	_pending.clear()
	_cooldowns.clear()
	_next_line = 0.0
	_next_reaction = 0.0
	_hits.clear()
	_groaning = false


func _take(cue: StringName) -> AudioStream:
	# Keep the shuffle bags across Try Again so alternate performances get heard.
	var choices: Array = _remaining.get(cue, [])
	if choices.is_empty():
		choices = _pools[cue].duplicate()
		_remaining[cue] = choices
	var index: int
	if not _last.has(cue) and cue in FIRST:
		var starters: Array = FIRST[cue]
		index = choices.find(starters[rng.randi_range(0, starters.size() - 1)])
	else:
		index = rng.randi_range(0, choices.size() - 1)
		if choices.size() > 1 and choices[index] == _last.get(cue):
			index = (index + 1) % choices.size()
	_last[cue] = choices.pop_at(index)
	return _last[cue]


func cancel(cue: StringName) -> void:
	for i in range(_pending.size() - 1, -1, -1):
		if _pending[i].cue == cue:
			_pending.remove_at(i)


func request(cue: StringName, priority: Priority, ttl := 0.0, chance := 1.0, delay := 0.0) -> void:
	if rng.randf() > chance or clock < _cooldowns.get(cue, 0.0):
		return
	if clock < _cooldowns.get(priority, 0.0):
		return
	for job in _pending:
		if job.cue == cue:
			return
	var job := {"cue": cue, "priority": priority, "at": clock + delay, "until": clock + delay + ttl}
	if ttl > 0.0 or delay > 0.0:
		_pending.append(job)
	elif _pending.is_empty() and _can_play(priority):
		_play(job)


func _can_play(priority: Priority) -> bool:
	# Let the impact finish before a warning triggered by that same hit.
	if _groaning and reaction.playing:
		return false
	if priority <= Priority.WARNING:
		return not speech.playing or priority < _priority
	return clock >= _next_line and not speech.playing and not reaction.playing


func _play(job: Dictionary) -> void:
	var cue: StringName = job.cue
	_priority = job.priority
	reaction.stop()
	speech.stream = _take(cue)
	speech.play()
	spoken.emit(cue)
	_next_line = clock + GAP
	if _priority == Priority.WARNING:
		_cooldowns[cue] = clock + 30.0
	if COOLDOWNS.has(_priority):
		var bounds: Vector2 = COOLDOWNS[_priority]
		_cooldowns[_priority] = clock + rng.randf_range(bounds.x, bounds.y)


func groan(heavy: bool) -> void:
	_hits.append(&"heavy" if heavy else &"light")
	_play_next_hit()


func _play_next_hit() -> void:
	# Let the start of each cry come through, even for hits in the same frame.
	# A new impact can cut the tail short without layering multiple voices.
	if _hits.is_empty() or (_groaning and reaction.playing and reaction.get_playback_position() < GROAN_ONSET_SEC):
		return
	_groaning = true
	reaction.stream = _take(_hits.pop_front())
	reaction.volume_db = -5.0 if speech.playing else 0.0
	reaction.play()


func react(cue: StringName, chance := 1.0, gap := 3.0) -> void:
	if clock < _next_reaction or reaction.playing or speech.playing or rng.randf() > chance:
		return
	_groaning = false
	reaction.stream = _take(cue)
	reaction.volume_db = 0.0
	reaction.play()
	_next_reaction = clock + gap


func _process(delta: float) -> void:
	clock += delta
	_play_next_hit()
	var best := {}
	for i in range(_pending.size() - 1, -1, -1):
		var job := _pending[i]
		if job.until < clock:
			_pending.remove_at(i)
		elif job.at <= clock and (best.is_empty() or job.priority <= best.priority):
			best = job
	if not best.is_empty() and _can_play(best.priority):
		_pending.erase(best)
		_play(best)
	# Duck only the score, leaving enemy telegraphs and the playlist fades intact.
	if _music_bus >= 0:
		var current := AudioServer.get_bus_volume_db(_music_bus)
		var target := -8.0 if speech.playing else 0.0
		if not is_equal_approx(current, target):
			var rate := 70.0 if speech.playing else 10.0
			AudioServer.set_bus_volume_db(_music_bus, move_toward(current, target, rate * delta))
