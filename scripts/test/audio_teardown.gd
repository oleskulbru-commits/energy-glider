extends RefCounted

## The mixer releases stopped streams on its own clock, even under --fixed-fps.
## Observe their lifetime without keeping the playbacks alive in the test.
var _playbacks: Array[WeakRef] = []


func track(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer3D or node is AudioStreamPlayer2D:
		if node.playing:
			_playbacks.append(weakref(node.get_stream_playback()))
	for child in node.get_children():
		track(child)


func wait_for_release(tree: SceneTree) -> bool:
	var deadline := Time.get_ticks_msec() + 1000
	for playback in _playbacks:
		while playback.get_ref() != null:
			if Time.get_ticks_msec() >= deadline:
				return false
			await tree.process_frame
	return true
