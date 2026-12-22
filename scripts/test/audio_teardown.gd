extends RefCounted

## The mixer releases stopped streams on its own clock, even under --fixed-fps.
## Observe their lifetime without keeping the playbacks alive in the test.
var _playbacks: Array[WeakRef] = []


func track(voice: Node) -> void:
	# Both AudioStreamPlayer and AudioStreamPlayer3D expose the active playback.
	if voice.playing:
		_playbacks.append(weakref(voice.get_stream_playback()))


func wait_for_release(tree: SceneTree) -> bool:
	var deadline := Time.get_ticks_msec() + 1000
	for playback in _playbacks:
		while playback.get_ref() != null:
			if Time.get_ticks_msec() >= deadline:
				return false
			await tree.process_frame
	return true
