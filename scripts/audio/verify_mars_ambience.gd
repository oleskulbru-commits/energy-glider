extends SceneTree

## godot --headless --script res://scripts/audio/verify_mars_ambience.gd
var failed := false


func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failed = true


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var audio := preload("res://scripts/test/audio_teardown.gd").new()
	var bus := AudioServer.get_bus_index(&"Ambience")
	_check(bus >= 0 and AudioServer.get_bus_send(bus) == &"SFX", "Ambience must follow the SFX slider")
	for scene in ["game_world", "test/badlands_test", "test/fractured_wasteland_test"]:
		var orphans := Node.get_orphan_node_ids().size()
		var world: Node = load("res://scenes/" + scene + ".tscn").instantiate()
		var course := world if scene == "game_world" else world.get_node("SubViewport/Course")
		# Exercise the real terrain samplers and audio without streaming meshes or running combat.
		var fixture := Node3D.new()
		for key in ["TerrainManager", "PlayerRig", "DayNightCycle", "WindField", "WindStreaks", "MarsAmbience"]:
			if scene != "game_world" and key in ["WindField", "WindStreaks"]:
				continue
			var child := course.get_node(key)
			child.owner = null
			course.remove_child(child)
			fixture.add_child(child)
		world.free()
		var terrain := fixture.get_node("TerrainManager") as TerrainManager
		terrain.stream_chunks = false
		var board := fixture.get_node("PlayerRig/Glider") as GliderPlayer
		var clock := fixture.get_node("DayNightCycle") as DayNightCycle
		var sound := fixture.get_node("MarsAmbience")
		root.add_child(fixture)
		clock.time_normalized = 0.25
		board.global_position = Vector3(-250, 4, 0)
		board._smoothed_clearance = GliderPhysics.BASE_HEIGHT
		sound._process(2.0)
		var wind := sound.get_node("Wind") as AudioStreamPlayer
		var sand := sound.get_node("Sand") as AudioStreamPlayer
		for voice: AudioStreamPlayer in [wind, sand]:
			audio.track(voice)
			var stream := voice.stream as AudioStreamWAV
			_check(voice.playing and voice.bus == &"Ambience" and stream.stereo
				and stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "Stereo loop " + voice.name)
			_check(is_equal_approx(voice.volume_linear, 1.0), "Daytime level " + voice.name)

		board._smoothed_clearance = 5.0
		sound._process(0.1)
		_check(sand.volume_linear > 0.02 and sand.volume_linear < 1.0, "Jump should fade the sand")
		sound._process(2.0)
		_check(sand.volume_linear < 0.03 and is_equal_approx(wind.volume_linear, 0.75), "Airborne mix")
		board._smoothed_clearance = GliderPhysics.BASE_HEIGHT
		board.global_position.x = -1250.0
		sound._process(2.0)
		_check(is_equal_approx(sand.volume_linear, 1.0 if scene == "game_world" else 0.0),
			"Sand should recede over rock in " + scene)

		board.global_position.x = -250.0
		var tower := Node3D.new()
		fixture.add_child(tower)
		tower.add_to_group("upgrade_tower")
		tower.global_position = board.global_position
		clock.time_normalized = 0.95
		sound._process(60.0)
		_check(sound.get_child_count() == 2 and wind.playing and sand.playing, "Only wind and sand at towers")
		_check(is_equal_approx(wind.volume_linear, 0.65) and is_equal_approx(sand.volume_linear, 0.65),
			"Night should quiet the same two loops")

		if scene == "game_world":
			var field := fixture.get_node("WindField") as WindField
			var streaks := fixture.get_node("WindStreaks") as WindStreaks
			streaks.sand_opacity = 0.0
			sound._process(2.0)
			_check(sand.volume_linear < 0.001 and wind.volume_linear > 0.5, "Hidden sand must be quiet")
			field.wind_strength = 0.0
			sound._process(2.0)
			_check(wind.volume_linear < 0.001, "Still air")
			streaks.sand_opacity = 0.7
			field.wind_strength = 8.0
			clock.time_normalized = 0.25
			sound._process(2.0)
			_check(wind.volume_linear > 0.99 and sand.volume_linear > 0.99, "Dawn should restore both loops")

		board.free()
		sound._process(0.1)
		_check(not sound.is_processing() and not wind.playing and not sand.playing, "Cleanup")
		fixture.free()
		await process_frame
		_check(Node.get_orphan_node_ids().size() == orphans, "Orphan nodes after freeing " + scene)
	_check(await audio.wait_for_release(self), "Ambience playback survived teardown")
	if not failed:
		print("Mars ambience passed")
	quit(int(failed))
