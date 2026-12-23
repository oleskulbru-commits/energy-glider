extends AudioStreamPlayer

## Muzzle reports overlap here. WeaponAudio handles cycling, pellets and critical hits.
const DIR := "res://assets/audio/weapons/shotgun/"
const BLASTS := [
	preload(DIR + "blast_1.wav"),
	preload(DIR + "blast_2.wav"),
	preload(DIR + "blast_3.wav"),
	preload(DIR + "blast_4.wav"),
]

var _shot := 0
var _last_frame := -1


func _ready() -> void:
	(get_parent() as AutoShotgun).fired.connect(_on_fired)
	($"../../Glider" as GliderPlayer).run_ended.connect(stop)


func _on_fired(follow_up: bool, _critical: bool) -> void:
	if not playing:
		play()
	var voices := get_stream_playback() as AudioStreamPlaybackPolyphonic
	# Double Trouble can resolve two cones on one tick. Share their transient.
	var frame := Engine.get_physics_frames()
	if frame != _last_frame:
		voices.play_stream(BLASTS[_shot % BLASTS.size()], 0.0, -1.5 if follow_up else 0.0)
		_shot += 1
		_last_frame = frame
