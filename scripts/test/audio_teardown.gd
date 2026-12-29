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


## A seed change can replace the scene originally instantiated by a course test.
## Capture the live voices before removing their players from the tree.
func unload_scene(tree: SceneTree) -> bool:
	# Loadout feedback plays on an autoload and can outlive the last checkpoint.
	track(tree.root.get_node("MenuAudio"))
	if tree.current_scene != null:
		track(tree.current_scene)
		tree.unload_current_scene()
		await tree.process_frame
	return await wait_for_release(tree)


func wait_for_release(tree: SceneTree) -> bool:
	var deadline := Time.get_ticks_msec() + 1000
	for playback in _playbacks:
		while playback.get_ref() != null:
			if Time.get_ticks_msec() >= deadline:
				return false
			await tree.process_frame
	return true
