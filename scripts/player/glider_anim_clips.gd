class_name GliderAnimClips

const LOCOMOTION: Array[String] = [
	"Eve_Idle",
	"Eve_Idle_To_Forward",
	"Eve_Forward",
	"Eve_Turn_Left",
	"Eve_Turn_Right",
]
const AIR: Array[String] = ["Eve_Jump", "Eve_Glide", "Eve_Land"]
const BOOST: Array[String] = ["Eve_Forward_To_Boost", "Eve_Boost"]
const BRAKE: Array[String] = ["Eve_Forward", "Eve_Boost"]
const SAIL: Array[String] = ["Sail_Deploy", "Sail_Up", "Sail_Down"]

const LOOP_LINEAR: Array[String] = [
	"Eve_Idle",
	"Eve_Forward",
	"Eve_Turn_Left",
	"Eve_Turn_Right",
	"Eve_Glide",
	"Eve_Boost",
	"Sail_Up",
]


const ALL_WIRED: Array[String] = [
	"Eve_Idle",
	"Eve_Idle_To_Forward",
	"Eve_Forward",
	"Eve_Turn_Left",
	"Eve_Turn_Right",
	"Eve_Jump",
	"Eve_Glide",
	"Eve_Land",
	"Eve_Forward_To_Boost",
	"Eve_Boost",
	"Sail_Deploy",
	"Sail_Up",
	"Sail_Down",
]


static func is_wired(clip_name: String) -> bool:
	return clip_name in ALL_WIRED


static func apply_loop_linear(player: AnimationPlayer) -> void:
	if player == null:
		return
	for clip_name in LOOP_LINEAR:
		if not player.has_animation(StringName(clip_name)):
			continue
		var anim: Animation = player.get_animation(StringName(clip_name))
		anim.loop_mode = Animation.LOOP_LINEAR


static func correct_idle_mast(player: AnimationPlayer) -> void:
	# Both imported clips start with one frame of the mast's bind rotation.
	# Hold the first riding key through that frame, including on idle loop wraps.
	for clip in [&"Eve_Idle", &"Eve_Idle_To_Forward"]:
		if not player.has_animation(clip):
			continue
		var anim := player.get_animation(clip)
		var track := anim.find_track(^"GliderRoot/SailPivot", Animation.TYPE_ROTATION_3D)
		if track < 0 or anim.track_get_key_count(track) < 2:
			continue
		var first: Quaternion = anim.track_get_key_value(track, 0)
		var riding: Quaternion = anim.track_get_key_value(track, 1)
		if first.angle_to(riding) > deg_to_rad(45.0) and anim.track_get_key_time(track, 1) < 0.04:
			anim.track_set_key_value(track, 0, riding)
