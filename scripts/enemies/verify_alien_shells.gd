extends SceneTree

const CRAWLER := preload("res://scenes/enemies/crawler/swarm_pill.tscn")
const CHARGER := preload("res://scenes/enemies/crawler/charger_pill.tscn")
const LEAPER := preload("res://scenes/enemies/leaper_pill.tscn")
const CRAWLER_EDGE := preload("res://scripts/tools/bake_alien_shells.gd").CRAWLER_EDGE
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(CRAWLER, CRAWLER_EDGE)
	_check(CHARGER, roundi(CRAWLER_EDGE * ChargerPill.CRAWLER_VISUAL_SCALE_MULT))
	_check(LEAPER, 384)
	await process_frame
	await process_frame
	if not _failed:
		print("Alien shell scale, filtering, shared materials and fragments verified.")
	quit(int(_failed))


func _check(scene: PackedScene, size: int) -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var pill := scene.instantiate() as SwarmPill
	world.add_child(pill)
	var shell := _shell(pill)
	var other := scene.instantiate()
	_expect(shell != null and shell == _shell(other), "Expected a shared shell on " + pill.name)
	other.free()
	if shell:
		_expect(shell.texture_filter == BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS,
				"Shell filtering should match the rider")
		_expect(shell.roughness_texture == shell.metallic_texture, "Packed map was split")
		for texture: Texture2D in [shell.albedo_texture, shell.normal_texture, shell.roughness_texture]:
			_expect(texture != null and texture.get_size() == Vector2.ONE * size,
					"Wrong shell map size for " + pill.name)
			if texture:
				var image := texture.get_image()
				_expect(image.has_mipmaps() and image.is_compressed(), "Expected compressed mipmaps")
	if scene != LEAPER:
		pill.take_damage(9999, Vector3.RIGHT)
		var count := 0
		for burst in world.get_children():
			if burst is CrawlerDeathBurst:
				for shard: MeshInstance3D in burst.find_children("*", "MeshInstance3D", true, false):
					_expect(shard.get_active_material(0) == shell, "Shard should keep the living shell")
					count += 1
		_expect(count > 0, "Missing shards from " + pill.name)
	current_scene = null
	world.free()


func _shell(pill: Node) -> StandardMaterial3D:
	var model := pill.get_node_or_null("Visual/Model")
	if model:
		for body: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
			if body.skin != null:
				return body.get_active_material(0) as StandardMaterial3D
	return null


func _expect(ok: bool, message: String) -> void:
	if not ok:
		_failed = true
		push_error(message)
